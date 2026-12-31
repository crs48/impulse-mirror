import { Accordion } from "@base-ui-components/react/accordion";

const items = [
  {
    q: "Does it block my apps?",
    a: "No. Impulse Mirror prompts you to reflect, and opens the app after. You can easily skip if now isn't the time.",
  },
  {
    q: "Where does my data go?",
    a: "Your reflections stay on your iPhone unless you choose to share them. No account is needed. Impulse Mirror sends nothing to an AI service on its own: your notes go to one only when you tap Ask an AI About It and pick the app, or give it the copied text or the file yourself. Voice notes are transcribed on your device and the audio is deleted afterwards.",
  },
  {
    // Describes the streams privacy.md documents rather than denying them. The
    // TelemetryDeck app id ships blank today, so nothing is actually sent; if
    // that changes, this answer is already correct. See privacy.md.
    q: "Do you track me or use analytics?",
    a: "No advertising identifiers, and no profile of you. The app can send us two kinds of diagnostics: anonymous crash reports, and counts of named events like finishing onboarding. Both are on unless you switch them off in Settings, and neither can contain anything you wrote or said.",
  },
  {
    q: "How does it pop up before I open an app?",
    a: "A personal automation in Apple's Shortcuts app calls Impulse Mirror the moment you open one of your apps. Setup takes about a minute, and you choose how often it comes up.",
  },
  {
    q: "Is it trying to make me use my phone less?",
    a: "No. Any app can be used in ways that serve you and ways that don't, and only you can tell which is which. Impulse Mirror shows you your own patterns and leaves the deciding to you.",
  },
];

export default function Faq() {
  return (
    <Accordion.Root
      multiple={false}
      defaultValue={[0]}
      className="flex flex-col gap-2.5"
    >
      {items.map((it, i) => (
        <Accordion.Item
          key={it.q}
          value={i}
          className="overflow-hidden rounded-[18px]"
          style={{ background: "var(--card)", boxShadow: "var(--card-shadow)" }}
        >
          <Accordion.Header>
            <Accordion.Trigger className="group flex w-full cursor-pointer items-center justify-between gap-4 px-[22px] py-[18px] text-left hover:bg-[rgba(60,60,67,0.03)]">
              <span className="text-[16px]" style={{ fontWeight: 590 }}>
                {it.q}
              </span>
              <svg
                width="13"
                height="13"
                viewBox="0 0 12 12"
                fill="none"
                aria-hidden="true"
                className="flex-none transition-transform group-data-[panel-open]:rotate-45 group-data-[panel-open]:[&>path]:stroke-[#1d1d1f]"
              >
                <path
                  d="M6 1v10M1 6h10"
                  stroke="rgba(60,60,67,0.5)"
                  strokeWidth="1.7"
                  strokeLinecap="round"
                />
              </svg>
            </Accordion.Trigger>
          </Accordion.Header>
          <Accordion.Panel
            className="px-[22px] pb-5 text-[15px] leading-[1.6]"
            style={{ color: "var(--text-soft)", textWrap: "pretty" }}
          >
            {it.a}
          </Accordion.Panel>
        </Accordion.Item>
      ))}
    </Accordion.Root>
  );
}
