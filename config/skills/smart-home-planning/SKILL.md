---
name: smart-home-planning
description: Plan a smart home: choose a hub, protocols (Matter, Thread, Zigbee, Z-Wave, Wi-Fi), devices, network setup and security. Use for "how do I build a smart home", device choice, or hub questions.
---
# Smart home planning

Ask in one message what you do not know: home type and size, budget, phones in the household
(iPhone, Android), existing devices, whether they want everything to work without the internet,
and who else lives there. Then:

1. **Pick the brain.** Local-first control (Home Assistant on a small always-on box) works without
   the cloud; a vendor hub (Apple Home, Google Home, Alexa, SmartThings) is simpler but cloud
   dependent. Recommend one and say what the user gives up.
2. **Pick protocols by job.** Zigbee and Z-Wave: battery sensors, switches, long range through
   mesh, no Wi-Fi congestion. Thread with Matter: newer, vendor-neutral, needs border routers.
   Wi-Fi: plugs, cameras, anything mains-powered and chatty. Avoid mixing five ecosystems.
3. **Order of purchase.** Start with the hub, then two or three high-value, low-risk pieces
   (lighting, presence or door sensors, a thermostat), and live with them before adding more.
4. **Network and security.** Put IoT devices on their own VLAN or guest network; block their
   internet access where they work locally; keep the hub updated; use unique passwords and
   two-factor on the cloud account; no port forwarding to the hub, use a VPN or a vetted remote
   access service instead; cameras and locks get the most care. This links to the security field.
5. **Failure planning.** What happens in a power or internet outage? Every critical device
   (door lock, heating) must still work by hand.
6. **State what you are unsure of.** Device compatibility and prices change; say which parts the
   user must verify on the vendor's page (use `@websearch` and `@web` for current facts).

Output: a short plan with the hub, protocol per device group, an ordered shopping list, and a
security checklist.
