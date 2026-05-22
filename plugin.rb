# frozen_string_literal: true

# name: sktvd-club-bridge
# about: WordPress → Discourse subscription state sync for Скотоводы Club. Receives HMAC-signed webhook from sktvd-auth (skotovody.com) on WC Subscription status changes and updates the `members` Discourse group accordingly. Also serves the /membership pricing page.
# version: 0.2.0
# authors: bzrkv
# url: https://github.com/bzrkv/skotovody-club
# required_version: 3.0.0

register_asset "stylesheets/club-membership.scss"

# `truck` is not in Discourse's default SVG sprite subset (unlike `house` /
# `star`), so the Ассоциированный tier icon rendered as an empty <use> ref.
# Bake it into the sprite. `ruble-sign` is already shipped — no need to add.
register_svg_icon "truck"

after_initialize do
  module ::SktvdClubBridge
    PLUGIN_NAME = "sktvd-club-bridge"
    MEMBERS_GROUP_NAME = "members"
    SIGNATURE_HEADER = "HTTP_X_SKTVD_SIGNATURE"
    EVENT_HEADER     = "HTTP_X_SKTVD_EVENT"

    class Engine < ::Rails::Engine
      engine_name PLUGIN_NAME
      isolate_namespace SktvdClubBridge
    end

    # Configuration source.
    #
    # The HMAC shared secret MUST be set via Discourse Site Settings (string),
    # not environment variable — Site Settings are encrypted in DB and admin-UI
    # editable. Add a `sktvd_club_webhook_secret` site setting at install time.
    #
    # Phase 1 we reuse the SSO secret here (same value on both sides) to avoid
    # secret-explosion. If a future security review demands separation, change
    # to a dedicated setting.
    def self.webhook_secret
      SiteSetting.respond_to?(:discourse_connect_secret) ? SiteSetting.discourse_connect_secret : nil
    end
  end

  # --------------------------------------------------------------------------
  # Webhook receiver controller
  # --------------------------------------------------------------------------
  class ::SktvdClubBridge::WebhookController < ::ApplicationController
    requires_plugin SktvdClubBridge::PLUGIN_NAME

    # Webhook from external system — bypass anti-CSRF and other browser-targeted
    # guards. HMAC signature is our authentication.
    skip_before_action :verify_authenticity_token, only: [:subscription_sync]
    skip_before_action :preload_json, only: [:subscription_sync]
    skip_before_action :check_xhr, only: [:subscription_sync]
    skip_before_action :redirect_to_login_if_required, only: [:subscription_sync] rescue nil

    def subscription_sync
      raw_body = request.body.read
      request.body.rewind if request.body.respond_to?(:rewind)

      unless verify_signature(raw_body, request.env[SktvdClubBridge::SIGNATURE_HEADER])
        Rails.logger.warn("[sktvd-club-bridge] invalid signature from #{request.remote_ip}")
        return render json: { error: "invalid signature" }, status: 401
      end

      payload = JSON.parse(raw_body) rescue nil
      return render json: { error: "invalid json" }, status: 400 unless payload.is_a?(Hash)

      external_id = payload["external_id"].to_s
      target_is_member = !!payload["is_club_member"]

      if external_id.empty?
        return render json: { error: "external_id required" }, status: 400
      end

      user = User.joins(:single_sign_on_record)
                 .where(single_sign_on_records: { external_id: external_id })
                 .first

      unless user
        # Not necessarily an error — user might not have logged into Discourse yet.
        # SSO payload on first login will sync membership state from WP. Acknowledge
        # the webhook so WP doesn't retry forever.
        Rails.logger.info("[sktvd-club-bridge] no user for external_id=#{external_id} (will sync on first SSO login)")
        return render json: { state: "deferred", reason: "user_not_in_discourse_yet" }
      end

      members_group = Group.find_by(name: SktvdClubBridge::MEMBERS_GROUP_NAME)
      unless members_group
        Rails.logger.error("[sktvd-club-bridge] members group not found — admin must create it before enabling webhook")
        return render json: { error: "members_group_not_configured" }, status: 500
      end

      current_is_member = members_group.users.exists?(user.id)

      if target_is_member == current_is_member
        log_event(user, payload, "already_in_sync")
        return render json: { state: "already_in_sync", user_id: user.id }
      end

      if target_is_member
        members_group.add(user)
        log_event(user, payload, "added_to_members")
        render json: { state: "applied", action: "added", user_id: user.id }
      else
        members_group.remove(user)
        log_event(user, payload, "removed_from_members")
        render json: { state: "applied", action: "removed", user_id: user.id }
      end
    rescue => e
      Rails.logger.error("[sktvd-club-bridge] unexpected error: #{e.class} #{e.message}\n#{e.backtrace.first(5).join("\n")}")
      render json: { error: "internal_server_error" }, status: 500
    end

    private

    def verify_signature(raw_body, signature_header)
      secret = SktvdClubBridge.webhook_secret
      return false unless secret.is_a?(String) && !secret.empty?
      return false unless signature_header.is_a?(String) && !signature_header.empty?

      expected = OpenSSL::HMAC.hexdigest("sha256", secret, raw_body)
      ActiveSupport::SecurityUtils.secure_compare(expected, signature_header)
    end

    def log_event(user, payload, action)
      details = {
        sub_id:     payload["subscription_id"],
        old_status: payload["old_status"],
        new_status: payload["new_status"],
        tier:       payload["tier"],
        app_status: payload["application_status"],
        action:     action,
      }
      UserHistory.create!(
        action:           UserHistory.actions[:custom],
        acting_user_id:   Discourse.system_user.id,
        target_user_id:   user.id,
        custom_type:      "sktvd_club_bridge",
        details:          details.to_json,
      )
      Rails.logger.info("[sktvd-club-bridge] #{action} user=#{user.id} (#{user.username}) #{details.except(:action).to_json}")
    end
  end

  # --------------------------------------------------------------------------
  # Membership page — client-rendered static page at /membership
  #
  # The route-map (assets/javascripts/discourse/sktvd-membership-route-map.js)
  # defines the Ember route; this controller serves the SPA shell so a direct
  # load / refresh of /membership doesn't 404. Public — guests must see it.
  # --------------------------------------------------------------------------
  class ::SktvdClubBridge::MembershipController < ::ApplicationController
    requires_plugin SktvdClubBridge::PLUGIN_NAME

    skip_before_action :check_xhr
    skip_before_action :redirect_to_login_if_required rescue nil

    def index
      render "default/empty"
    end
  end

  # --------------------------------------------------------------------------
  # Route mount
  # --------------------------------------------------------------------------
  Discourse::Application.routes.append do
    post "/sktvd-club/subscription-sync" => "sktvd_club_bridge/webhook#subscription_sync"
    get "/membership" => "sktvd_club_bridge/membership#index"
  end
end
