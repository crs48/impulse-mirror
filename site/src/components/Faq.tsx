import { Accordion } from "@base-ui-components/react/accordion";

const items = [
  {
    q: "Does it block my apps?",
    a: "No. Attention Mirror never blocks and never adds a timer. It asks why you're opening an app, then lets you continue immediately — or back out, if you'd rather.",
  },
  {
    q: "Where does my data go?",
    a: "Nowhere. Everything you log in the app stays on your device — there's no account, no server behind it, and we never upload what you reflect on. You can export it as JSON anytime.",
  },
  {
    q: "Do you track me or use analytics?",
    a: "Not in the way that word usually means. The app has no analytics and sends nothing on its own. Our website uses privacy-preserving, cookieless analytics — aggregate visit counts, no cookies, no personal profiles, nothing sold — plus error reporting so we can fix what breaks. That's why there's no cookie banner: there's nothing to consent to. The full details are in our Privacy Policy.",
  },
  {
    q: "How does it pop up before I open an app?",
    a: "You create a one-time Shortcuts automation (\"when Instagram opens, run Attention Mirror\"). The app walks you through it during onboarding. Apple has no way to do this automatically — but it only takes about a minute per app.",
  },
  {
    q: "Is it trying to make me use my phone less?",
    a: "Not exactly. The goal is awareness, not abstinence. If you notice you're doomscrolling and decide to keep going — that's fine. Now you know.",
  },
];

export default function Faq() {
  return (
    <Accordion.Root
      className="border-y"
      style={{ borderColor: "var(--hairline)" }}
    >
      {items.map((it) => (
        <Accordion.Item
          key={it.q}
          className="py-1"
          style={{ borderTop: "0.5px solid var(--hairline)" }}
        >
          <Accordion.Header>
            <Accordion.Trigger className="group flex w-full items-center justify-between py-5 text-left text-lg font-medium">
              <span>{it.q}</span>
              <span
                className="ml-4 transition-transform group-data-[panel-open]:rotate-45"
                style={{ color: "var(--text-mute)" }}
              >
                +
              </span>
            </Accordion.Trigger>
          </Accordion.Header>
          <Accordion.Panel className="pb-5" style={{ color: "var(--text-mute)" }}>
            {it.a}
          </Accordion.Panel>
        </Accordion.Item>
      ))}
    </Accordion.Root>
  );
}
