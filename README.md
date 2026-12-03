# Logbook

Logbook is a time tracker for people with busy schedules and **frequent context switches** who still need detailed records of their time.
It makes switching between projects and tasks fast, and it stays out of your way: no heavy features, no complicated interface.

**One screen.**
Everything that matters is in view: your projects on the left, your time entries on the right, and a small _player_ at the bottom that shows what is being tracked.  
**One click.**
One click switches to another project, one click resumes a task you worked on earlier, one click extends an entry to fill a gap in your day.
Every edit is saved the moment you make it.  
**AI first.**
Logbook exposes all of its data and actions to your AI agent, so you can shape your own workflow and connect it to _any_ other tool you use.

![Logbook with a day of time entries and a running timer](design/screenshot.png)

## Why Logbook

I built Logbook for myself, and I hope it helps you too.
Every time tracker I tried did too much, and the extras got in the way of the one thing I do many times a day: saying "I am working on X now".
Features such as reports or calendar integrations suit many people, but they never fit my own workflows.
I had to either compromise or write a lot of code to make them work for me.
Logbook focuses on the one thing that has to be fast and reliable, tracking time across frequent context switches, and leaves every other workflow to your own AI agent.

## AI first

To spark some ideas, here are three things Logbook does not do for you, but enables your AI agent to do:

**Calendar to time entries.**
Write a skill that reads today's Google Calendar and books each event in Logbook, following your own conventions:

* Which calendar details map to which project or task.
* Whether the event title becomes the note of the entry.
* How earlier entries help choose the right project and note automatically, especially for recurring events.
* Which external IDs to add, so that the agent can tell which events it has already booked.

**Any report you like.**
Ask: "Make me a nice HTML report of last month for acme, with hours per week and per task, and mark everything that went over its estimate."
That beats any dashboard I could have built into the app, because you decide what the report looks like and what it focuses on today.

**A front end for the company time sheet.**
Tell your agent: "Get my entries from the company time sheet and create them in Logbook like this: the customer becomes the group, the task becomes the project, the booking text becomes the note.
Also record the ID of each entry as an external ID."
You then track your time in Logbook during the day, and at the end of it you say: "Add all my entries to the company time sheet."
Your agent checks which entries are already there and adds only the new ones.

## External IDs

External IDs exist only for your automations and AI agents.
Every time entry can carry a list of them, which tells your agent whether the entry has a counterpart in another system, such as a company time sheet or a calendar.
The app shows the IDs your agent adds, but Logbook does nothing else with them, and you cannot edit them in the app.

**Example**  
A Google Calendar event may appear in Logbook with an external ID such as `urn:gcal:event:20d2b6ut4ib7l58295b96jh275_R20261112T083000@2026-11-27`.
The event is recurring, so the ID ends with the date of the specific occurrence.

## The APIs

While Logbook runs, it serves a local JSON-RPC 2.0 API at `127.0.0.1:48213/v1/rpc`; call `rpc.discover` to get its OpenRPC contract.
The MCP API is served at `/mcp`, and Claude Code can connect to it directly:

```bash
# Print the token:
grep ~/Library/Containers/dev.alexdoes.logbook/Data/Library/Application\ Support/dev.alexdoes.logbook/config.toml -e '^token' | cut -d "'" -f 2

# Add the server to Claude Code, for all your projects:
claude mcp add --scope user --transport http logbook http://127.0.0.1:48213/mcp \
  --header "Authorization: Bearer <token>"
```

Claude Desktop needs a stdio bridge such as `mcp-remote`.

## License

Logbook is licensed under the GNU Affero General Public License, version 3 or later.
See [LICENSE](LICENSE).

Copyright © 2026 Alex Krause.

The interface uses the fonts Figtree and Fraunces, which ship with the app under the SIL Open Font License 1.1.
Their licenses are in [`packages/logbook_app/assets/fonts`](packages/logbook_app/assets/fonts).
