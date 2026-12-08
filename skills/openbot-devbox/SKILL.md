---
name: openbot-devbox
description: List the OpenBot agents on the NAS, send one a task from Devbox, and retrieve its answer.
---

Run in an OMP session on Devbox:

- `openbot-link list` lists the agents with **Permissions → Local scripts** enabled.
- `openbot-link run 'Agent name or ID' 'Task description'` queues one message and waits up to 60 seconds for an answer. Check `status`, `answer`, and `error` in the returned JSON.
- `openbot-link status AGENT_ID DELIVERY_ID` reads that delivery without sending another message. `run` prints the IDs to stderr immediately after queueing. If still queued or running, check the same delivery later instead of running the command again.

If the bot is waiting for a person, handle its question or approval in OpenBot. Do not pass passwords, API keys or other secrets in a task. Do not call the OMP Devbox agent as part of a delegation back from OpenBot.
