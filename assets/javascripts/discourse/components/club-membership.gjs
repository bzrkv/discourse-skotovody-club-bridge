// ClubMembership — the /membership pricing page. Implements MEMBERSHIP_SPEC
// (design_handoff_club_skotovody 2): S1 hero · S2 three tier cards ·
// S3 comparison table · S4 FAQ accordion.
//
// All «Подать заявку» / «Запросить статус» CTAs lead to the application
// form on skotovody.com — the tier is auto-derived from the form answer,
// it is not a manual purchase here.

import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { fn, get } from "@ember/helper";
import { on } from "@ember/modifier";
import { eq } from "truth-helpers";
import icon from "discourse/helpers/d-icon";

const APPLY_URL = "https://skotovody.com/club-zayavka/";

const TIERS = [
  {
    tag: "Основной тариф",
    icon: "house",
    name: "Действительный",
    who: "Фермер · КФХ · ЛПХ · кооператив · частное лицо",
    desc: "Тариф для тех, кто занимается мясным скотоводством — на своём хозяйстве или работая по найму.",
    price: "до 15 000",
    period: "₽ / год",
    formField: "«Фермер / КФХ / ЛПХ / Кооператив / Частное лицо»",
    tone: "forest",
    cta: "Подать заявку",
    primary: true,
  },
  {
    tag: "Для поставщиков",
    icon: "truck",
    name: "Ассоциированный",
    who: "Поставщики оборудования и услуг",
    desc: "Производители техники, кормов, премиксов, ИО-материала; ветсервисы, консультанты, перевозчики.",
    price: "30 000",
    period: "₽ / год",
    formField: "«Поставщик»",
    tone: "ochre",
    cta: "Подать заявку",
    primary: false,
  },
  {
    tag: "По приглашению",
    icon: "star",
    name: "Почётный",
    who: "Эксперты · студенты · профильные медиа",
    desc: "Учёные, преподаватели профильных вузов, авторы отраслевых изданий и студенты-профильники.",
    price: "0",
    // spec data has "₽ · выдаётся вручную", but the price already renders
    // "0 ₽" — keeping the ₽ here doubled it. Dropped for a clean read.
    period: "· выдаётся вручную",
    formField: "«Эксперт» / «Студент» / «Медиа»",
    tone: "terracotta",
    cta: "Запросить статус",
    primary: false,
  },
];

const TONES = ["forest", "ochre", "terracotta"];

// label + a cell per tier; val: true → check, "—" → dash, string → text
function feat(label, v0, v1, v2) {
  return {
    label,
    cells: [
      { tone: TONES[0], val: v0 },
      { tone: TONES[1], val: v1 },
      { tone: TONES[2], val: v2 },
    ],
  };
}

const FEATURES = [
  feat("Чтение всех 9 разделов клуба", true, true, true),
  feat("Создание тем, ответы, лайки", true, true, true),
  feat("Личные сообщения и упоминания", true, true, true),
  feat("Доступ к Базе знаний", true, true, true),
  feat("Участие в голосованиях и AMA", true, true, true),
  feat("Раздел «Купи-продай» (частные объявления)", true, "—", "—"),
  feat("Раздел «Промо от поставщиков»", "—", true, "—"),
  feat("Приоритетная поддержка", "—", true, true),
  feat("Бейдж в профиле", "Член клуба", "Поставщик", "Почётный участник"),
];

const FAQ = [
  {
    q: "Как определяется мой тариф?",
    a: "Автоматически — на основе ответа в форме заявки. Вы указываете, в качестве кого вступаете (фермер / КФХ / поставщик / эксперт и т.п.), и платформа подбирает соответствующий тариф. Никакой ручной перепутаницы.",
  },
  {
    q: "Можно ли сменить тариф позже?",
    a: "Да — через обращение к администрации. Например, если ваше КФХ начало предоставлять платные услуги другим хозяйствам, имеет смысл перейти на «Ассоциированный».",
  },
  {
    q: "Что если меня не одобрят?",
    a: "Деньги не списываются до одобрения. Оплата проходит уже после подтверждения вашей заявки. Если заявку отклонят — платить не придётся.",
  },
  {
    q: "Есть ли пробный период?",
    a: "Нет. Пробного периода не предусмотрено — вступление в клуб сразу по полному тарифу после одобрения заявки.",
  },
  {
    q: "Что входит в «Почётный»?",
    a: "Все возможности участника без оплаты и со специальным бейджем в профиле. Статус присваивается администрацией экспертам, студентам профильных вузов и профильным медиа.",
  },
];

export default class ClubMembership extends Component {
  applyUrl = APPLY_URL;
  tiers = TIERS;
  features = FEATURES;
  faq = FAQ;

  // S4 — first item open by default
  @tracked openFaq = 0;

  @action
  toggleFaq(index) {
    this.openFaq = this.openFaq === index ? -1 : index;
  }

  <template>
    <div class="sktvd-mb">

      {{! ─── S1 · HERO ─── }}
      <section class="sktvd-mb-hero">
        <div class="sktvd-mb-wrap">
          <nav class="sktvd-mb-crumbs">
            <a href="/">Клуб</a>
            <span aria-hidden="true">›</span>
            <span class="sktvd-mb-crumbs-here">Тарифы и членство</span>
          </nav>
          <span class="sktvd-mb-eyebrow-pill">
            {{icon "ruble-sign"}}
            Стоимость членства
          </span>
          <h1 class="sktvd-mb-h1">Три категории участников клуба</h1>
          <p class="sktvd-mb-lead">
            Тариф определяется
            <strong>автоматически</strong>
            на основе ответа в форме заявки — кем вы заявляетесь, тем и
            становитесь.
          </p>
        </div>
      </section>

      {{! ─── S2 · TIER CARDS ─── }}
      <section class="sktvd-mb-wrap sktvd-mb-tiers">
        {{#each this.tiers as |t|}}
          <div class="sktvd-mb-tier --{{t.tone}} {{if t.primary 'is-primary'}}">
            <span
              class="sktvd-mb-tier-tag {{if t.primary '--floating'}}"
            >{{t.tag}}</span>

            <div class="sktvd-mb-tier-head">
              <span class="sktvd-mb-tier-icon">{{icon t.icon}}</span>
              <div>
                <h2 class="sktvd-mb-tier-name">{{t.name}}</h2>
                <div class="sktvd-mb-tier-who">{{t.who}}</div>
              </div>
            </div>

            <p class="sktvd-mb-tier-desc">{{t.desc}}</p>

            <div class="sktvd-mb-tier-price">
              {{! ₽ comes from the period ("₽ / год"); only the zero price
                  carries its own ₽ — matches membership.jsx mockup }}
              <span class="sktvd-mb-tier-price-num">
                {{if (eq t.price "0") "0 ₽" t.price}}
              </span>
              <span class="sktvd-mb-tier-price-per">{{t.period}}</span>
            </div>

            <div class="sktvd-mb-tier-derive">
              {{icon "circle-info"}}
              <span><strong>Подбирается автоматически</strong>
                {{t.formField}}.</span>
            </div>

            <a href={{this.applyUrl}} class="sktvd-mb-tier-cta">{{t.cta}}</a>
          </div>
        {{/each}}
      </section>

      {{! ─── S3 · COMPARISON ─── }}
      <section class="sktvd-mb-wrap sktvd-mb-compare">
        <div class="sktvd-mb-eyebrow">Сравнение возможностей</div>
        <h2 class="sktvd-mb-h2">Что входит в каждый тариф</h2>

        {{! desktop table }}
        <div class="sktvd-mb-table">
          <div class="sktvd-mb-trow sktvd-mb-thead">
            <div class="sktvd-mb-tfeat">Возможность</div>
            {{#each this.tiers as |t|}}
              <div class="sktvd-mb-tcell">
                <span class="sktvd-mb-dot --{{t.tone}}"></span>
                {{t.name}}
              </div>
            {{/each}}
          </div>
          {{#each this.features as |f|}}
            <div class="sktvd-mb-trow">
              <div class="sktvd-mb-tfeat">{{f.label}}</div>
              {{#each f.cells as |c|}}
                <div class="sktvd-mb-tcell --val --{{c.tone}}">
                  {{#if (eq c.val true)}}
                    {{icon "check"}}
                  {{else if (eq c.val "—")}}
                    <span class="sktvd-mb-dash">—</span>
                  {{else}}
                    <span class="sktvd-mb-valtext">{{c.val}}</span>
                  {{/if}}
                </div>
              {{/each}}
            </div>
          {{/each}}
        </div>

        {{! mobile — one stack per tier }}
        <div class="sktvd-mb-table-mobile">
          {{#each this.tiers as |t ti|}}
            <div class="sktvd-mb-mcard">
              <div class="sktvd-mb-mcard-head --{{t.tone}}">
                <span class="sktvd-mb-dot --{{t.tone}}"></span>
                {{t.name}}
              </div>
              {{#each this.features as |f|}}
                <div class="sktvd-mb-mrow">
                  <span class="sktvd-mb-mrow-label">{{f.label}}</span>
                  <span class="sktvd-mb-mrow-val --{{t.tone}}">
                    {{#let (get f.cells ti) as |c|}}
                      {{#if (eq c.val true)}}
                        {{icon "check"}}
                      {{else if (eq c.val "—")}}
                        <span class="sktvd-mb-dash">—</span>
                      {{else}}
                        <span class="sktvd-mb-valtext">{{c.val}}</span>
                      {{/if}}
                    {{/let}}
                  </span>
                </div>
              {{/each}}
            </div>
          {{/each}}
        </div>
      </section>

      {{! ─── S4 · FAQ ─── }}
      <section class="sktvd-mb-wrap sktvd-mb-faq">
        <div class="sktvd-mb-faq-head">
          <div class="sktvd-mb-eyebrow --forest">Вопросы и ответы</div>
          <h2 class="sktvd-mb-h2">Часто задаваемые</h2>
        </div>
        <div class="sktvd-mb-acc">
          {{#each this.faq as |item index|}}
            <div class="sktvd-mb-acc-item">
              <button
                type="button"
                class="sktvd-mb-acc-q"
                {{on "click" (fn this.toggleFaq index)}}
              >
                <span>{{item.q}}</span>
                <span
                  class="sktvd-mb-acc-toggle {{if
                    (eq this.openFaq index)
                    'is-open'
                  }}"
                >+</span>
              </button>
              {{#if (eq this.openFaq index)}}
                <div class="sktvd-mb-acc-a">{{item.a}}</div>
              {{/if}}
            </div>
          {{/each}}
        </div>
      </section>

    </div>
  </template>
}
