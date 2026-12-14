# Smart home reference folder

Put here what the `smarthome` agent should know about YOUR home (Markdown or text):

- `my-home.md`: rooms, the hub, protocols in use, and a table of devices with their Home
  Assistant entity ids (for example `light.hall`, `binary_sensor.front_door`, `person.dani`).
- Notes you collect: Home Assistant docs pages you saved, device manuals, your own automations.

The agent searches this folder before answering and takes entity ids only from here or from you:

    localcode search "front door sensor" --path ~/.local/share/localcode/knowledge/smarthome

Nothing is uploaded. Keep passwords, tokens and addresses out of these files.
