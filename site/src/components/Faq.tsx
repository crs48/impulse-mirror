import { Accordion } from "@base-ui-components/react/accordion";

const items = [
  {
    q: "Does it block my apps?",
    a: "No. Nothing is ever locked or delayed. The reflection screen appears, you answer or skip, and you go straight into the app you reached for. Skip is always one tap.",
  },
  {
    q: "Where does my data go?",
    a: "What you write goes nowhere. Every reach, reflection, and transcript lives on your phone. There is no account. Voice notes are transcribed on-device and the audio is deleted after. iCloud sync is in the works, so your mirror will follow you across your Apple devices, still with no account and still unreadable to us. There is a small server, but it only does two things: check a subscription receipt if you subscribe, and record whether each week's review was written — never a word you wrote. The one time your words leave your phone: the weekly AI review sends that week's reflections from your device directly to an AI service, with tracking off and storage disabled. It never touches our servers.",
  },
  {
    q: "Do you track me or use analytics?",
    a: "No analytics and no advertising identifiers. The one exception: anonymous crash reports go to Sentry so we can fix bugs. A crash report never includes your reflections, your reaches, or anything you wrote or said.",
  },
  {
    q: "How does it pop up before I open an app?",
    a: "A personal automation in Apple's Shortcuts app opens Impulse Mirror the moment you open a chosen app. Impulse Mirror walks you through setting it up, one step at a time, with a picture of every tap.",
  },
  {
    q: "Is it trying to make me use my phone less?",
    a: "No. The only goal is awareness. It counts your reaches and plays your own reasons back to you. What you do with that is entirely up to you.",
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
