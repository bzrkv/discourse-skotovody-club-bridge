import DiscourseRoute from "discourse/routes/discourse";

// Static membership / pricing page — public (guests must see it).
export default class MembershipRoute extends DiscourseRoute {
  titleToken() {
    return "Тарифы и членство";
  }
}
