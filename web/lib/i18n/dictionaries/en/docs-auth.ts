import type { DocsAuthDict } from "../types";

/**
 * English reference dictionary for `app/[locale]/docs/auth/page.tsx`
 * ("Connect a provider"). Every command and lookup order is checked against
 * docs/INSTALL.md §8, docs/PROVIDERS.md (local models), and the CLI
 * definitions in crates/cli/src/lib.rs (`auth`, `login`) and
 * crates/account-cli/src/lib.rs (`account`).
 */
export const docsAuth: DocsAuthDict = {
  metaTitle: "Connect a provider · Selfactor TUI Docs",
  metaDescription:
    "Give Selfactor TUI a model: save a provider key, check which key is in use, or run a local model with no key. A Selfactor TUI account is optional.",
  bodyClassName: "text-ink-soft leading-relaxed",
  title: "Connect a provider",
  lede:
    "Selfactor TUI needs a model to answer. Save a key for a hosted provider, or point Selfactor TUI at a model running on your own machine. You pay the provider directly; no Selfactor TUI account is involved.",
  sections: [
    {
      id: "save-key",
      title: "Save a provider key",
      blocks: [
        {
          p: "Get an API key from your provider, then save it. Selfactor TUI asks for the key and does not echo it. DeepSeek is the default provider, so it is the example here.",
        },
        {
          code: `stui auth set --provider deepseek
stui auth status --provider deepseek`,
          lang: "Terminal",
        },
        {
          p: "`auth status` names the source in use — config file, secret store, or environment variable — and shows only the last four characters. In a script, pipe the key in with `--api-key-stdin` instead of typing it.",
        },
        {
          p: "You can also connect from inside Selfactor TUI: press F3 (or type `/provider`), choose a provider, paste the key, then pick a model.",
        },
      ],
    },
    {
      id: "which-key",
      title: "Know which key is used",
      blocks: [
        { p: "When a key is set in more than one place, the first match in this order wins:" },
        {
          steps: [
            "`--api-key` on the command line, for one run.",
            "`api_key` in `~/.stui/config.toml`.",
            "The secret store written by `stui auth set`.",
            "The provider's environment variable, such as `DEEPSEEK_API_KEY`.",
          ],
        },
        {
          p: "Exporting a new environment variable therefore does not replace a key you saved earlier. If a rotated key keeps failing, run `auth status` to see which source is active, then save the new key or clear the stored one:",
        },
        { code: "stui auth clear --provider deepseek", lang: "Terminal" },
        { note: "A reported credential source is not proof that a key is accepted by the provider. `doctor --json` is an offline structural report; `doctor --probe-api` explicitly contacts the selected service and may incur provider usage." },
        {
          p: "On Linux the secret store is a private file (mode 0600) under `~/.stui/secrets/`, not an OS keyring. `stui doctor --probe-api` makes one test call to confirm that the key and the network both work.",
        },
      ],
    },
    {
      id: "other-providers",
      title: "Use another provider or a local model",
      blocks: [
        {
          p: "`stui auth list` shows the credential state Selfactor TUI reports for each provider. For an API-key route, use `stui auth set --provider <name>` or its documented environment variable; OAuth and local routes have their own setup.",
        },
        {
          p: "Save a key for another hosted provider, then select it and a model:",
        },
        {
          code: `stui auth set --provider anthropic
stui --provider anthropic --model claude-sonnet-5-5`,
          lang: "Terminal",
        },
        {
          p: "A server you run yourself (vLLM, SGLang, Ollama) needs no API key by default. Connect a loopback endpoint, then select the model tag it serves:",
        },
        {
          code: `stui --provider vllm --model <model-tag>`,
          lang: "Terminal",
        },
        {
          p: "The [models page](/models) lists providers, local setups, and how to switch models mid-session.",
        },
      ],
    },
    {
      id: "account",
      title: "Selfactor TUI accounts",
      blocks: [
        {
          p: "A provider key and a Selfactor TUI account are different things. Local use never needs an account. The 0.10.6 preview supports sign-in for existing accounts. Cloud computers are invite-only. Provider keys stay on your machine with `stui auth set`.",
        },
        {
          rows: [
            ["stui login", "Sign in through your browser with a one-time code."],
            ["stui account status", "Show which account this profile is signed in to."],
            ["stui account logout", "Remove this profile's session."],
          ],
          codeTerms: true,
        },
        {
          p: "`stui login` does not accept provider keys; those always go through `stui auth set`. The private Selfactor TUI secrets file stores the session by profile and service. [Sign in to Selfactor TUI](/docs/account) covers each surface step by step.",
        },
      ],
    },
  ],
  next: [
    {
      href: "/docs/guide",
      label: "Start your first task",
      note: "Open Selfactor TUI in a project and give it something concrete to do.",
    },
    {
      href: "/docs/modes",
      label: "Set modes and approvals",
      note: "Decide whether Selfactor TUI asks before it runs commands.",
    },
    {
      href: "/docs/trust",
      label: "See what leaves your machine",
      note: "What the provider receives, what stays local, and how to turn usage counting off.",
    },
  ],
  sourceNote:
    "Source documents: docs/INSTALL.md §8, docs/PROVIDERS.md, docs/STUI_AGENT.md · Update docs-map.ts when changing.",
};
