# Synthetic answers for the UI tests

Variants the demo can't produce (other roles, no financial access, a set goal, nothing to do, unread support).
Each is a recorded answer from `Contract/mock` with one change and `"synthetic": true`. The UI tests put this folder
before `Contract/mock`, so a variant named here wins.

Support (group 8): the demo has no support conversations, so `support_*.json` are built from the server's API shapes
(`MetriOwl.Support.APIShapes`): three conversations (one unread), a chat with user, team, system message, internal note,
an image and a diagnostic snapshot with consent, plus the answers of the write operations. Variants:
`support_conversation_get.noconsent` (only platform and version), `support_draft_create.unavailable` (409
`ai_unavailable`), `support_apps_list.empty` / `support_conversations_list.empty` (support set up nowhere),
`meta_get.level2` (API level 2 with `support-apps` and `support-message-paging`) and `meta_get.oldsupport` (an instance
without read state, support search, reply aids and reply images).

Numbers and search (group 9): the recordings answer the level-2 operations with 404, so these are built from the
server's API shapes: `insights_rating_distribution_get` (28 ratings, 10 of them one star), `usage_app_overview_get`,
`usage_app_versions_get` and `usage_app_errors_list` (a set-up app), `sales_goal_progress_get` (a goal in EUR, 73.5 %
reached) and `intelligence_anomaly_acknowledge`. Variants: `usage_app_overview_get.notconfigured` (usage analytics not
set up), `sales_overview_get.nosource` (no sales source connected). `meta_get.level2` also names `rating-distribution`,
`usage-read`, `anomaly-acknowledge`, `sales-goal-read` and `insights-app-filter`; without it the app acts as against an
instance that offers usage only in the web.

Notifications (group 10): `meta_get.push` (a team instance, not the demo, with `device-push` and `refresh-signals`),
`devices_self_get.push` (push available, no target yet), `devices_self_get.registered` (a target is set) and
`devices_self_push_set` (the instance accepts the target). The app stands in for the system with
`METRIOWL_MOCK_NOTIFICATIONS=notDetermined|denied|authorized` and for a team account with `METRIOWL_MOCK_ACCOUNT=team`.

Errors and empty states (group 11): `METRIOWL_MOCK_UNREACHABLE=home_summary,reviews_queue_list` makes every operation
whose name starts with one of the prefixes fail as if the instance could not be reached (`ErrorStatesUITests`).
