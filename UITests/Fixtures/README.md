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
