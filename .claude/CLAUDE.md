# Foxkeeper

Read [feature-map.md](../feature-map.md) before changing code. It says what exists, where it is, and what must stay true.

Keep it up to date. Update it in the same commit when you:

- add, remove, rename or move a feature, or the file that holds it
- change one of the rules under "What must stay true"
- learn something about Firefox or macOS that would trip up the next person
- add or change a `make` command, or how something is tested

Skip it for changes that affect none of these, such as a bug fix inside a function or new wording. Keep entries to a line or two, and
check that the paths and names you mention exist. The reasons behind decisions belong in [DESIGN.md](../DESIGN.md), not in the map.
