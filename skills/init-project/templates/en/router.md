# Orchestration in T3

- Follow the runtime role first, then the explicit brief. A child, reviewer or subagent follows its brief and standing limits, never delegates and skips the orchestration protocol. If unsure, do not delegate.
- Only the main thread (interactive or scheduled) reads `.agents/orchestration.md` before implementation. The active model coordinates the work. Respect the runtime’s tool and permission limits.
- Everyone must keep secrets, keys and `.env*` out of reads, copies, prompts and logs. Never weaken tests, validation or security rules. Push or open a PR only with user authorization.
- Children may use the network only to install authorized dependencies or as explicitly authorized in their brief.
