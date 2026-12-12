import type { DefaultTheme } from 'vitepress'

const sidebar: DefaultTheme.SidebarItem[] = [
  {
    "text": "How-to guides",
    "link": "/howto/"
  },
  {
    "text": "Kit: start here",
    "items": [
      { "text": "The core project", "link": "/howto/kit/core" },
      { "text": "The simulation core", "link": "/howto/kit/core-sim" }
    ]
  },
  {
    "text": "Kit: complete examples",
    "items": [
      { "text": "A shooting duel", "link": "/howto/kit/duel" },
      { "text": "One ball, many hands", "link": "/howto/kit/ball" }
    ]
  },
  {
    "text": "Kit: start and end a session",
    "items": [
      { "text": "Roles and launch settings", "link": "/howto/kit/roles" },
      { "text": "Play in a browser", "link": "/howto/kit/web" },
      { "text": "Play through Steam", "link": "/howto/kit/steam" },
      { "text": "A lobby with ready-up", "link": "/howto/kit/lobby" },
      { "text": "Chat and announcements", "link": "/howto/kit/chat" },
      { "text": "Players who leave and come back", "link": "/howto/kit/leaving" },
      { "text": "When the host leaves", "link": "/howto/kit/host-leaves" },
      { "text": "Hand the game to a new host", "link": "/howto/kit/migration" },
      { "text": "Save the game and load it later", "link": "/howto/kit/save" },
      { "text": "Limit, lock and remove players", "link": "/howto/kit/moderation" },
      { "text": "Bad network conditions", "link": "/howto/kit/network-conditions" },
      { "text": "Test with two windows", "link": "/howto/kit/testing" }
    ]
  },
  {
    "text": "Kit: put things in the world",
    "items": [
      { "text": "Pickups", "link": "/howto/kit/pickups" },
      { "text": "A creature the host controls", "link": "/howto/kit/npc" },
      { "text": "Rounds and a shared clock", "link": "/howto/kit/rounds" },
      { "text": "Player names", "link": "/howto/kit/names" },
      { "text": "Scoreboard", "link": "/howto/kit/scoreboard" },
      { "text": "Teams", "link": "/howto/kit/teams" },
      { "text": "Camera on your own player", "link": "/howto/kit/camera" }
    ]
  },
  {
    "text": "Kit: let players act",
    "items": [
      { "text": "Ask the host to do something", "link": "/howto/kit/commands" },
      { "text": "Make an action feel instant", "link": "/howto/kit/predicted" },
      { "text": "Health, damage and respawn", "link": "/howto/kit/health" },
      { "text": "An inventory", "link": "/howto/kit/inventory" },
      { "text": "Hand an object from player to player", "link": "/howto/kit/carry" },
      { "text": "An effect on every screen", "link": "/howto/kit/effects" },
      { "text": "Fire projectiles", "link": "/howto/kit/projectiles" },
      { "text": "Shoot with an instant hit", "link": "/howto/kit/hitscan" },
      { "text": "Shoot in a simulation game", "link": "/howto/kit/sim-shoot" },
      { "text": "A message to one player", "link": "/howto/kit/messages" }
    ]
  },
  {
    "text": "Replay",
    "items": [
      { "text": "The core project", "link": "/howto/replay/core" },
      { "text": "Complete example: coins for two", "link": "/howto/replay/coins" },
      { "text": "Roles and launch settings", "link": "/howto/replay/roles" },
      { "text": "A menu to host or join", "link": "/howto/replay/menu" },
      { "text": "Let a player ask for something", "link": "/howto/replay/second-request" },
      { "text": "Something after a delay", "link": "/howto/replay/respawn" },
      { "text": "Random numbers", "link": "/howto/replay/random" },
      { "text": "An effect for something that happened", "link": "/howto/replay/effects" },
      { "text": "Objects that come and go", "link": "/howto/replay/spawn" },
      { "text": "Shoot", "link": "/howto/replay/shoot" },
      { "text": "A ball that rolls and bounces", "link": "/howto/replay/ball" },
      { "text": "The physics core (Box3D)", "link": "/howto/replay/core-physics" },
      { "text": "When a player leaves", "link": "/howto/replay/leaves" },
      { "text": "Test the rules without the game", "link": "/howto/replay/rules-test" }
    ]
  }
]

export default sidebar
