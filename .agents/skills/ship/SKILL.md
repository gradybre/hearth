---
name: ship
description: Take finished work from the working tree to a reviewed, green pull request. The instructions live in .claude/skills/ship/SKILL.md; read that file. Does not merge.
---

# Ship a piece of work

**The steps live in [../../../.claude/skills/ship/SKILL.md](../../../.claude/skills/ship/SKILL.md). Read that file.**

This was a second copy of that skill, and it drifted the way a second copy
does. By the time anybody compared them it cited "`AGENTS.md` rule 8", "rule
5" and "small reviewable changes" — against a file that had itself been
reduced to a pointer and no longer contains any numbered rules at all. Three
dangling citations, each of which would have sent an agent looking for a rule
where there is none.

Worse than stale text, it was a stale *procedure*. Both copies told whoever
read them to run `supabase db push` before branching, naming no project — and
fixing that in one copy would have left the other telling the next agent to
write a migration into whichever database happened to be linked.

`AGENTS.md` records the same lesson from the same cause and reaches the same
conclusion: "So there is one copy now, and this is a pointer to it."
