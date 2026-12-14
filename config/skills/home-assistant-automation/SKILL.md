---
name: home-assistant-automation
description: Write or fix Home Assistant automations, scripts and scenes in YAML. Use for any request to automate something in a smart home ("turn the lights on at sunset", "notify me when the door is open").
---
# Home Assistant automations

1. **Know the home first.** Read the user's home file if it exists:
   `localcode search "<room or device>" --path ~/.local/share/localcode/knowledge/smarthome`.
   Use only entity ids that appear there or that the user gave you. If you need one you do not
   have, write it as `light.TODO_hall` and list it under "Entities to confirm". Never invent
   an id and present it as real.
2. **Write the automation in current syntax** (2024.10 and later): `triggers:` with `- trigger:`,
   `conditions:`, `actions:` with `- action: light.turn_on` and `target: {entity_id: ...}`. Give
   every automation an `alias` and a unique `id`. Do not mix `platform:` and `trigger:` styles.
3. **Quote states.** `to: "on"`, `state: "home"`. Unquoted `on`/`off`/`yes`/`no` become booleans.
4. **Prefer robust triggers:** a state change with `for:` to ignore flapping, `sun` events with an
   `offset`, `numeric_state` with thresholds and a hysteresis gap, `mode: restart` or `single`
   chosen on purpose and stated.
5. **Guard risky actions.** Locks, alarm disarm, garage doors, heaters and anything unattended need a
   condition (someone home, time window, confirmation via a notification action). Never auto-unlock
   a door from a non-authenticated trigger. Say why in one line.
6. **Check before showing.** Run `localcode hacheck --text '<yaml>'` (single quotes, `\n` for line breaks, no apostrophes inside, no pipes). Fix every
   ERROR and consider every WARN. Tell the user it is a structural check and that they should
   still run Home Assistant's own configuration check before reloading.
7. **Never apply anything.** You write YAML for the user to paste; you do not call Home Assistant.

## Output
- The YAML in one code block.
- `What it does:` two lines.
- `Entities to confirm:` ids you were not given, or `none`.
- `Check:` the `hacheck` result.
- `Risks:` anything that could do something unwanted, or `none`.
