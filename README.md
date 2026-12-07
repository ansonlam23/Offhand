# Offhand

A macOS menu bar app that clicks and types in other apps for you, without touching your mouse.

You describe what you want in plain English ("keep clicking Queue every 3 seconds until the page says Match Found"). Offhand reads the target app's Accessibility tree (or a Chrome page over the DevTools Protocol), asks an LLM to turn your instruction into a small JSON macro, and saves it. Replays run with no LLM calls. If a step stops working because the app changed, Offhand makes one LLM call with what's on screen now, fixes just that step, and saves the fix.

Everything goes through `AXUIElement` actions or Chrome DevTools Protocol commands, so your cursor never moves and the target can sit in the background. Offhand never falls back to real mouse events: if a button can't be pressed through Accessibility, it tells you instead.

## Build and run

Needs macOS 14+ and Xcode 16 (or the matching command line tools).

```sh
make app     # builds build/Offhand.app
make run     # builds and opens it
make test    # unit tests
make cli     # builds offhandctl, a debugging CLI (.build/debug/offhandctl)
```

Offhand lives in the menu bar (no Dock icon). On first launch it asks for Accessibility access and notices on its own once you grant it.

### Signing and the Accessibility permission

macOS ties the Accessibility grant to the app's code signature. `scripts/build-app.sh` signs with the first "Apple Development" or "Developer ID Application" certificate in your keychain, so the grant survives rebuilds. Set `OFFHAND_SIGN_IDENTITY` to pick a specific one. With no certificate it falls back to ad-hoc signing, and you'll have to switch Offhand off and on again in System Settings after every build.

## Using it

1. **Settings…**: pick a provider and model, paste an API key, and press Test Connection.
2. **New Macro…**: pick a running app or a tab in Offhand's Chrome, describe the task, and press Generate (⌘↩). Check the steps in the preview; the JSON underneath can be edited by hand. Run tries it without saving; Save adds it to the menu.
3. Each saved macro has a submenu with Run, Stop, Edit JSON…, Show in Finder and Move to Trash. The menu bar icon fills in while something runs.
4. **⌃⌥⌘.** stops every running macro from anywhere.

You get a notification when a macro finishes, fails, or needs a step repaired.

### Native apps

Offhand presses buttons with `AXPress` (or `AXConfirm`/`AXPick`/`AXOpen`, or by selecting rows and tabs), sets text through `AXValue`, and reads values and labels. Key shortcuts go through the app's own menu items when one matches (⌘S presses File › Save), Return and Escape become `AXConfirm`/`AXCancel`, and anything else is posted to the app's process as keyboard events, which also works in the background.

Elements are found by their Accessibility identifier first, then role and title, then their position in the tree.

macOS hides other apps' windows from Accessibility while the screen is locked, so native macros can't run then. Offhand says so instead of failing in some vaguer way.

### Chrome

Web pages need Offhand's own Chrome window: a separate profile in `~/Library/Application Support/Offhand/ChromeProfile`, started with `--remote-debugging-port=9333`. (Chrome 136 and later won't open the debugging port on your normal profile.) Use "Open Chrome" in New Macro or Offhand's Chrome › Open. Offhand reuses that window if it's already open, and works in background tabs and behind other windows.

To skip signing in to everything again, use Offhand's Chrome › Copy Logins From Your Chrome and pick your profile (or `offhandctl chrome import "Person 1"`). It copies only what keeps you signed in to websites (cookies, saved passwords, site storage) plus history and bookmarks, typically a few hundred megabytes. Your own profile is only read. Extensions and their data (crypto wallets included), autofill, open tabs and Chrome's own Google sign-in are left behind: a copied Chrome sign-in that got signed out would sign your real Chrome out too. Both Chromes share the copied website sessions, so logging out of a site in one logs you out in the other. It's a snapshot, so copy again when you want newer logins.

The debugging port only listens on localhost, but anything running as you on this Mac can drive that Chrome profile without asking, including every login in it. That's the trade-off for copying your logins in. If it bothers you, sign in only to the sites your macros need. Change the port with `defaults write io.github.ansonlam23.offhand chromePort 9444`.

## LLM providers

| Provider | Default model | Notes |
|---|---|---|
| OpenRouter (default) | `nvidia/nemotron-3.5-super-vl:free` | Any OpenRouter model id. Free models cost nothing but are rate limited. |
| Claude | `claude-haiku-5-5` | Structured outputs, so replies always match the schema. Opus, Sonnet 5.5 and Fable models also get Anthropic's server-side fallbacks, so a declined request is retried on a model that will answer. |
| OpenAI | `gpt-5-mini` | Tool calling. |
| Ollama | `gemma3:4b` | Local, at `http://localhost:11434` by default. |

Generating a macro sends one request with a trimmed snapshot of the target: about 1,000 tokens for a simple page and up to about 6,000 for a busy app like Finder. On Haiku 5.5 that's well under a cent.

Small local models are hit-or-miss on loops. In testing, gemma3:4b sometimes left out a loop's "until" condition, and llama3.2:3b often couldn't produce a valid macro. Check the preview, or use a bigger model.

Every provider gets the same prompt and JSON schema. A reply that doesn't validate is sent back once with the problem spelled out. The code is in `Sources/OffhandCore/LLM`: adding a provider means writing one `complete(_:)` method.

API keys are stored in your login Keychain, one per provider. `offhandctl` also reads them from `OFFHAND_<PROVIDER>_KEY` or the usual `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` and `OPENROUTER_API_KEY`.

### Privacy

When you generate a macro or a step gets repaired, your instruction and a text snapshot of the target app or page (labels, values, visible text) go to the provider you picked. Replays send nothing. Every prompt and reply is written to `~/Library/Application Support/Offhand/logs/llm.log`, and run activity to `runs.log` in the same folder, so those files can contain whatever was on screen.

## Macro format

Macros are JSON files in `~/Library/Application Support/Offhand/macros/`, written to be edited by hand:

```json
{
  "name" : "Queue until match",
  "prompt" : "keep clicking the Queue button every 3 seconds until the page says Match Found",
  "target" : { "chrome" : "https://example.com/queue" },
  "steps" : [
    {
      "do" : "loop",
      "interval" : 3,
      "maxIterations" : 1000,
      "until" : { "check" : "textAppears", "text" : "Match Found" },
      "steps" : [
        { "do" : "press", "element" : { "role" : "button", "title" : "Queue", "selector" : "#queue" } }
      ]
    }
  ]
}
```

A native target looks like `{ "app" : "Calculator", "bundleId" : "com.apple.calculator" }`.

| Step | Fields |
|---|---|
| `press` | `element` |
| `type` | `element`, `text` (replaces the field's contents) |
| `focus` | `element` |
| `key` | `combo`, like `return`, `escape`, `tab`, `cmd+s`, `shift+tab` |
| `wait` | `seconds` |
| `waitFor` | `condition`, optional `timeout` (seconds, default 10) |
| `loop` | `steps`, optional `until` (a condition), `interval` (default 1), `maxIterations` (default 100) |
| `stop` | none |

`press`, `type` and `focus` take `"optional": true` to skip quietly when the element isn't there.

An `element` has any of `id` (Accessibility identifier), `role`, `title`, `path` (native, like `AXWindow[0]/AXGroup[1]/AXButton[2]`) and `selector` (CSS, web pages).

A condition is `{"check": "exists" | "gone", "element": {...}}` or `{"check": "textAppears" | "textGone", "text": "..."}`. Text checks ignore case and match part of the visible text.

A loop checks `until` before each round and keeps checking during the interval, so it stops as soon as the condition is true. Inside a loop, a button that worked in an earlier round and is briefly missing (say it turned into "Cancel") is skipped rather than treated as broken.

## offhandctl

A small CLI over the same code, for seeing what Offhand sees and trying things from a terminal:

```sh
offhandctl apps                                  # running apps
offhandctl tree Calculator                       # the snapshot an LLM would get
offhandctl press Calculator 7                    # press a button in the background
offhandctl key TextEdit cmd+s
offhandctl chrome open http://localhost:8765/queue-test.html
offhandctl chrome tabs
offhandctl generate --tab queue "keep clicking Queue every 3 seconds until it says Match Found" --save
offhandctl run Examples/queue-until-match.json
offhandctl llm-test --provider ollama
```

`run`, `generate` and `llm-test` take `--provider` and `--model` to override the app's settings. Run `offhandctl` with no arguments for everything else. It uses your terminal's Accessibility permission, so the terminal app needs to be allowed too.

## Trying it by hand

- **Native, in the background**: open Calculator and switch to another app. Run `offhandctl press Calculator 7` (or Debug › Test: Press 7 in Calculator). A 7 appears and your cursor stays put.
- **Chrome**: `cd Examples && python3 -m http.server 8765`, then `offhandctl run Examples/queue-until-match.json`. It opens the test page in Offhand's Chrome and presses Queue every 3 seconds until "Match Found" shows up, about 7 seconds in. Put another tab or app in front first if you like.
- **Generating**: in New Macro, pick the test page's tab and ask for the same thing. With Ollama running you can test without an API key: set the provider to Ollama and `ollama pull gemma3:4b`.
- **Repair**: edit a saved macro's `selector` and `title` to something that doesn't exist and run it. Offhand asks the LLM once, fixes the step, and saves it; the next run makes no LLM calls.
- **Stop**: start a long loop and press ⌃⌥⌘.

## License

MIT
