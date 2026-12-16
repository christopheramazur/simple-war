+++
id = "skill-graphify"
order = 90
fixed = false
generated_from = ".agents/skills/graphify/SKILL.md"
+++
## Skill: graphify
Answer structural questions about Simple War's code (where is X defined, who calls it, what uses this class, how do A and B connect, what would a change affect) from the code knowledge graph with `hx graph`, before grepping or reading files. Covers GDScript (src/, tests/, addons/simple_war_tools/), the Python harness and the Markdown docs. Not for game design rules (read the GDD) or content data (data/ is not in the graph).
Before that kind of work, read `.agents/skills/graphify/SKILL.md` and follow it.
