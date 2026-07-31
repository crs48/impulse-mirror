// The bench's UI primitives (0058), in shadcn's vendored-source shape.
//
// Written here rather than pulled with `shadcn add` for two reasons. The CLI
// wants an interactive preset picker it will not skip; and more usefully, the
// bench needs a small, unexciting set, so vendoring them by hand keeps the page
// free of components it never renders.
//
// Base UI (`@base-ui/react`) backs the two primitives that genuinely earn a
// library — Dialog and Tabs, where focus trapping, escape handling and roving
// tabindex are real work. Everything else is a native element with classes,
// which for a local dev tool is the right amount of machinery.
//
// Base UI is also what shadcn/ui defaults to as of July 2026 and what `site/`
// already uses, so the repo has one primitive library rather than two.

import { Dialog as BaseDialog } from "@base-ui/react/dialog";
import { Tabs as BaseTabs } from "@base-ui/react/tabs";
import type { ComponentProps, ReactNode } from "react";

import { cn } from "@/lib/utils.ts";

// MARK: - Button

const BUTTON_VARIANTS = {
  default: "bg-panel-2 border-line hover:border-accent",
  primary: "bg-accent text-[#0a0d14] border-accent font-semibold hover:brightness-110",
  ghost: "bg-transparent border-line hover:border-accent",
  danger: "bg-transparent border-line hover:border-bad hover:text-bad",
} as const;

const BUTTON_SIZES = {
  default: "px-3 py-1.5 text-sm",
  sm: "px-2 py-0.5 text-[11px]",
} as const;

export function Button({
  className, variant = "default", size = "default", ...props
}: ComponentProps<"button"> & {
  variant?: keyof typeof BUTTON_VARIANTS;
  size?: keyof typeof BUTTON_SIZES;
}) {
  return (
    <button
      type="button"
      className={cn(
        "cursor-pointer rounded-lg border text-ink transition-colors",
        "disabled:cursor-default disabled:opacity-45 disabled:border-line",
        BUTTON_VARIANTS[variant], BUTTON_SIZES[size], className,
      )}
      {...props}
    />
  );
}

// MARK: - Text inputs

export function Input({ className, ...props }: ComponentProps<"input">) {
  return (
    <input
      className={cn(
        "w-full rounded-lg border border-line bg-panel-2 px-2 py-1.5 text-ink",
        "outline-none focus:border-accent",
        className,
      )}
      {...props}
    />
  );
}

export function NumberInput({ className, ...props }: ComponentProps<"input">) {
  return <Input type="number" className={cn("w-24", className)} {...props} />;
}

export function Textarea({ className, ...props }: ComponentProps<"textarea">) {
  return (
    <textarea
      spellCheck={false}
      className={cn(
        "w-full resize-y rounded-lg border border-line bg-panel-2 p-2",
        "font-mono text-xs text-ink outline-none focus:border-accent",
        className,
      )}
      {...props}
    />
  );
}

export function Select({ className, children, ...props }: ComponentProps<"select">) {
  return (
    <select
      className={cn(
        "max-w-full rounded-lg border border-line bg-panel-2 px-2 py-1.5 text-ink",
        "outline-none focus:border-accent",
        className,
      )}
      {...props}
    >
      {children}
    </select>
  );
}

export function Checkbox({ className, children, ...props }: ComponentProps<"input">) {
  return (
    <label className="flex items-center gap-1.5 py-1 text-sm">
      <input
        type="checkbox"
        className={cn("accent-accent", className)}
        {...props}
      />
      {children}
    </label>
  );
}

// MARK: - Layout and chrome

export function Panel({ className, ...props }: ComponentProps<"section">) {
  return (
    <section
      className={cn("rounded-card border border-line bg-panel", className)}
      {...props}
    />
  );
}

export function SectionHeading({ className, ...props }: ComponentProps<"h2">) {
  return (
    <h2
      className={cn(
        "mb-2 text-xs font-semibold uppercase tracking-[0.08em] text-ink-dim",
        className,
      )}
      {...props}
    />
  );
}

export function Muted({ className, ...props }: ComponentProps<"p">) {
  return <p className={cn("text-xs text-ink-dim", className)} {...props} />;
}

const BADGE_TONES = {
  neutral: "border-line text-ink-dim",
  ok: "border-good text-good",
  warn: "border-warn text-warn",
  fail: "border-bad text-bad",
} as const;

export function Badge({
  className, tone = "neutral", ...props
}: ComponentProps<"span"> & { tone?: keyof typeof BADGE_TONES }) {
  return (
    <span
      className={cn(
        "rounded-full border px-2 py-0.5 font-mono text-[10px] whitespace-nowrap",
        BADGE_TONES[tone], className,
      )}
      {...props}
    />
  );
}

/** A segmented control. Buttons with aria-pressed, which is all this needs. */
export function ToggleGroup<T extends string>({
  value, onChange, options, label,
}: {
  value: T;
  onChange: (value: T) => void;
  options: { value: T; label: string }[];
  label: string;
}) {
  return (
    <div className="flex gap-1" role="group" aria-label={label}>
      {options.map((option) => (
        <Button
          key={option.value}
          size="sm"
          variant="ghost"
          aria-pressed={value === option.value}
          className={cn(
            "px-2.5 py-1 text-xs",
            value === option.value && "border-accent bg-panel-2",
          )}
          onClick={() => onChange(option.value)}
        >
          {option.label}
        </Button>
      ))}
    </div>
  );
}

// MARK: - Dialog (Base UI: focus trap, escape, backdrop, scroll lock)

export function Dialog({
  open, onOpenChange, title, description, children,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  description?: ReactNode;
  children: ReactNode;
}) {
  return (
    <BaseDialog.Root open={open} onOpenChange={onOpenChange}>
      <BaseDialog.Portal>
        <BaseDialog.Backdrop className="fixed inset-0 z-40 bg-black/65" />
        <BaseDialog.Popup
          className={cn(
            "fixed left-1/2 top-1/2 z-50 max-h-[90vh] w-[92vw] max-w-4xl",
            "-translate-x-1/2 -translate-y-1/2 overflow-auto",
            "rounded-card border border-line bg-panel p-5 text-ink outline-none",
          )}
        >
          <div className="mb-3 flex items-start justify-between gap-4">
            <div>
              <BaseDialog.Title className="text-base font-semibold">
                {title}
              </BaseDialog.Title>
              {description ? (
                <BaseDialog.Description className="mt-1 text-xs text-ink-dim">
                  {description}
                </BaseDialog.Description>
              ) : null}
            </div>
            <BaseDialog.Close render={<Button variant="ghost" size="sm" />}>
              Close
            </BaseDialog.Close>
          </div>
          {children}
        </BaseDialog.Popup>
      </BaseDialog.Portal>
    </BaseDialog.Root>
  );
}

// MARK: - Tabs (Base UI: roving tabindex, arrow keys)

export function Tabs({
  value, onValueChange, tabs, children,
}: {
  value: string;
  onValueChange: (value: string) => void;
  tabs: { value: string; label: string }[];
  children: ReactNode;
}) {
  return (
    <BaseTabs.Root
      value={value}
      onValueChange={(next) => onValueChange(String(next))}
    >
      <BaseTabs.List className="mb-3 flex gap-1">
        {tabs.map((tab) => (
          <BaseTabs.Tab
            key={tab.value}
            value={tab.value}
            className={cn(
              "cursor-pointer rounded-lg border border-line bg-transparent",
              "px-3 py-1 text-xs text-ink outline-none",
              "data-[selected]:border-accent data-[selected]:bg-panel-2",
            )}
          >
            {tab.label}
          </BaseTabs.Tab>
        ))}
      </BaseTabs.List>
      {children}
    </BaseTabs.Root>
  );
}

export function TabPanel({ value, children }: { value: string; children: ReactNode }) {
  return <BaseTabs.Panel value={value}>{children}</BaseTabs.Panel>;
}
