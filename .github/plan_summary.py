"""Print a short table from `terraform show -json`. Values are left out, because the logs are public."""
import json
import sys
from collections import Counter

plan = json.load(sys.stdin)
rows = []
for change in plan.get("resource_changes", []):
    actions = change["change"]["actions"]
    if actions in (["no-op"], ["read"]):
        continue
    rows.append((change["address"], "replace" if len(actions) > 1 else actions[0]))

print(f"### {sys.argv[1]}\n")
if not rows:
    print("No changes. What is running matches the code.")
else:
    counts = Counter(action for _, action in rows)
    print(", ".join(f"{n} to {action}" for action, n in sorted(counts.items())) + "\n")
    print("| Resource | Action |\n|---|---|")
    for address, action in rows:
        print(f"| `{address}` | {action} |")
