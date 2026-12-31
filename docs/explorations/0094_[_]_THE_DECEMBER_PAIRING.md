# The December Pairing: What One Call Changed

## Problem Statement

On 2026-12-26 Chris and Ananta went through the app together, with a shared list
of wishes from the weeks before. Two things ran through all of it.

**iOS 27 moved the ground.** Shortcuts folded automations into shortcuts, so the
setup guide described screens that no longer exist. Setting up is the one step
nobody can skip, and it was the step that had gone wrong.

**The app is good at asking and thin at looking back.** After a few months the
question comes too often to be answered every time, and there is no place to see
what the answers add up to: the dot plot stops at eight, one app cannot be looked
at further back than two weeks, and the export was misread by the very assistants
people hand it to (Claude took `intercepted` for "they did not open the app").

This document records what was decided, what was built, and what was looked into
and left alone, with the reason. The code cites it as 0094.

## Executive Summary

| Asked for | What was built | Start reading at |
|---|---|---|
| Onboarding for the new Shortcuts | A second set of steps and drawings for iOS 27; the old ones stay for iOS 26 and earlier | `Help/ShortcutWalk.swift` |
| Chrome, Safari, LinkedIn, Tagesschau, Squirrel News | Chrome and Safari join the catalog, LinkedIn was already there, the other two have no known address | `Core/SchemeRegistry.swift` |
| A custom app, or no app at all | Mirrors people name themselves | `Targets/MirrorName.swift` |
| A cooldown | The full screen opens once an hour per app; a notification asks in between. The length is a setting | `Core/ScreenCooldown.swift` |
| No close button, tap to type | Done, with a named way out of every state | `Reflection/ReflectionExits.swift` |
| A notification people answer | A tap on it lands on answers to choose from, and never overwrites words | `Reflection/OpenReflectNotice.swift` |
| An overview by week, month or any period | A page across all apps, with dates of one's own | `Overview/` |
| An export that explains itself | Schema 9: plain names and a description inside the file | `Core/ExportWords.swift` |
| One button to an assistant | "Ask an AI About It": the log as text, with a question to start from | `Core/AskText.swift` |
| Ask for App Store reviews | Apple's own prompt, only in a visit the person started | `Core/Visit.swift` |

No model changed. `SchemaV6` is still the current schema: everything new is a
value in a field that already existed, or device state that belongs to a device.

Trying all of it on iOS 17 turned up three faults in the version that is in the App
Store, one of them bad enough that no question appears when Shortcuts has to start the
app. They are cured here, and a reason not to wait long with the release (Three Faults
on iOS 17).

## The Setup Guide

iOS 27 has no Automation tab. An automation is now a shortcut with a trigger in
it, so the walk is a different one: create a shortcut, choose App as its trigger,
choose the app, add "Reflect Before Opening", choose the app a second time, test.
`ShortcutWalk` holds both walks as values and picks one by the version of iOS, so
the words, the drawings and the repair screen cannot come from different ones.
The old walk keeps its steps. Its first one now also names New Automation, the button
Shortcuts shows instead of a + while there is no automation yet.

Choosing the app twice is still the step that fails most. Apple does not tell an
action which app triggered it, on 27 as on 26.

**The guide was written from published pictures and Apple's own guide**, and
checked against seven pages that show the real screens. Nobody has walked it on a
phone with iOS 27 yet. That is the first item under Validation.

### The guide that vanished

Found on the way, and present in the version that is in the App Store: somebody who
started from Add a Mirror, went to Shortcuts to follow the steps and came back stood
at the choice of style again. The steps were gone, and the verdict of the test with
them. Seen on iOS 18.5 and 26.5; iOS 17.5 keeps the steps.

iOS photographs an app in light and in dark whenever it leaves the screen, for the
picture in the app switcher. On each of those turns SwiftUI may build what a cover
shows a second time, with all its state lost. It does that when the cover stands
inside a `ScrollViewReader` or before a `navigationDestination(item:)`, in a sheet
whose own screen stands before a `navigationDestination(for:)`. **A cover that holds
state has to be the outermost thing around its screen.** In `TrackedAppsView` it now
is, and `GuideCoverTests` turns the lights off and on.
`xcrun simctl ui <device> appearance dark` shows the same by hand.

### The test's button out of sight

Also in the App Store version: opening the last step of the guide left its button behind
the big "Open Shortcuts" button. The page scrolled to the step at once, but a scroll goes
only as far as the page reaches at that moment, and the page was still growing with the
step's drawer. It now scrolls again while the drawer opens.

### A step that opened crooked

Also in the App Store version, and seen only in slow motion: the first time a step was
opened it grew sideways too, with its drawing cut off at the right for a third of a
second. A step further down showed its lower part first. The drawer is now as wide as
the row from the start, and its content goes in before anything moves.

### Looked into: steps that float over Shortcuts

Another app loops a short clip of its steps in a picture-in-picture window, and both
owners liked it. A prototype works in the iPad simulators of iOS 17.5, 18.5 and
26.5. It was left out:

- It needs the background audio mode, although it plays nothing. Two developers
  report App Store rejections under guideline 2.5.4 for exactly that
  (supabitapp/supaterm#793, zapcooking/zapcooking_ios#162).
- iOS decides where the window stands, and it can cover the button of the step.
- One loop takes half a minute and mostly shows a step the person is not on.
  Another app tried that, gave it up, and shows all its steps at once now.

No iPhone simulator has picture in picture, so nobody has seen it on an iPhone. If
it comes back, the first thing to try on a phone is whether it runs without the
background mode.

### Looked into: a link that brings the automation with it

On iOS 27 a shared iCloud link can carry the trigger. That would turn six steps
into two. It was not built, because every part of it needs a phone to prove:

- The shortcut arrives switched **off**, and the person has to switch it on.
- It cannot work on iOS 26 and earlier.
- The links have to be made by hand, on a phone, from an owner's account.
- "Add Shortcut" sometimes does nothing (Apple's FB24252363), people are left in
  Shortcuts afterwards, and a copy somebody has installed is never updated.

The better of the two shapes is one shortcut for every app, which needs an extra
text input on our action, matched on the bundle identifier Shortcuts passes along.
The catalog holds no bundle identifiers today. The other shape, one link per app,
works with today's action and means some 190 links.

## Three Faults on iOS 17

All three are in the App Store version. None of them happens on iOS 18.5 or 26.5,
which is why nobody working on the app would have met them.

- **Shortcuts could not start the app.** With Impulse Mirror not running, the
  automation ended it, Shortcuts said that the app had quit, and no question appeared.
  iOS 17 builds the first screen in the background before it hands down what the window
  was given, so the home asked a database it did not have. The database now goes on the
  root view, in both apps.
- **Two taps froze it for good:** a mirror's card that opens the setup guide, and "See
  all entries". A screen that pushes a page with `navigationDestination(item:)` or
  `(isPresented:)` and reads `dismiss` or `openURL` itself is drawn again whenever the
  stack changes, and being drawn again changes the stack. `EnvironmentReader` reads the
  value in its place.
- **The search kept its keyboard** over the choice of a style and over the guide, after
  an app had been picked from the results.

No test on a newer iOS can see any of this broken, so `IOS17RulesTests` reads the first
two rules off the code. The iOS 17.5 simulator shows all three.

## More Apps

Chrome (`googlechrome://`) and Safari (`x-web-search://`) are in the catalog.

Chrome's address comes from its published source. It names no page, so Chrome comes
forward the way it was left.

**Safari has no address like that.** The obvious one, `x-safari-https://`, ends in "the
address is invalid" on iOS 17.5 and 18.5, and now and then on 26.5. With a page behind
it, Safari loads that page every time. An empty web search is the one address that opened
Safari without a complaint on all three. What it costs is an empty tab each time while
Safari is running: every address adds one, and none leads back to the page somebody was
on. Safari's own setting Close Tabs clears them away.

Both carry an empty `verifiedOn`, so `testEveryShippedSchemeHasAVerificationDate`
**fails until somebody has tapped them on a real iPhone** and written the date
down. That is what the test is for. `scripts/check-schemes.py` builds the page to
tap from and lists new addresses first. (It had been listing none at all since the
catalog changed shape.)

LinkedIn was there already. Tagesschau and Squirrel News have no address anyone
has published; they are on the wishlist with the best guess to try. Until one works,
a mirror somebody names (next section) covers them, asking by notification.

### Looked into: opening apps we have no address for

A helper shortcut with Apple's own "Open App" action could open anything, run
through `shortcuts://run-shortcut`. Another launcher ships this on iOS 26. It is
one more thing to install, and it has not been shown to work on 27.

## Mirrors People Name Themselves

A console game, the TV, a book, an app we do not list. The person types a name and
the mirror is finished: "I'm Reaching for It" on its page, or in the home row's
long-press menu, logs a reach and asks the question.

- **It is an ordinary `Target`** with no address, no bundle id and no catalog key
  (`Target.isCustom`; all three have to be empty). No schema change.
- **A tap is a reach** (`Surface.byHand`) and counts like any other. "Write a
  Reflection" (`manual`) still does not. Where code used to ask "is this
  `manual`?" to find out whether something arrived from outside, it now asks
  `Surface.startsInApp`.
- **Nothing about it is ever pending.** Until an automation has fired it shows no
  setup mark, no style and no pause. Connecting it to an app is offered quietly, after
  naming it and in a row on its page. It starts at Minimal, because we cannot send
  anyone back to it.
- **The typed name stays on the device.** The weekly review leaves these mirrors
  out whole, since a review sends every app's name to a writer over the network.
  Shortcuts sees the name because that is where it is picked, and so does the
  person's own export.
- **A name leads where it belongs.** Typing "instagram" sets up Instagram. A name
  already on the list opens that mirror, and a removed one comes back with its
  history. Renaming refuses the first two, so no two mirrors on the list share a name
  and none borrows the name of an app we can open.

Known edges: a connection in Shortcuts does not survive deleting and reinstalling
the app, since there is no frozen catalog key to hold on to. If the catalog later
learns an app somebody named by hand, the two stay two mirrors.

## The Cooldown

With several apps set up, the question came again every time somebody went back to
an app they had left a minute before. Now **the full screen opens for an app at most
once an hour**, and the opens in between ask with a notification. Without permission
for notifications the app just opens. `Settings > Cooldown` holds the length (every
time, 15 minutes, 30 minutes, 1 hour, 3 hours), and each mirror can have its own.

- **It changes how loudly we ask, never what is counted.** Every open is still a
  reach. `intercepted` is false only when nothing at all was shown.
- **It is not the 20 seconds.** `RetriggerGuard` breaks the loop and decides what one
  reach is. It stays fixed. `ScreenCooldown` has its own keys and its own window.
- **It runs from the last time the screen opened**, not from the last open of the
  app. Restarted by every open, it would never end for somebody who is in and out
  all day, and they are who the question is for.
- **It is said once, where it shows.** The first time an app opens quietly, a card on
  the home says so and offers notifications or another length. Everybody who has the
  app today gets the new default, so they have to hear about it.
- The guide's test always shows the screen and does not use up the first real one.
  Links, reflections started in the app and mirrors logged by hand neither wait for
  a cooldown nor start one.

**Why an hour.** It is a starting point and not a finding. In a model of a day with ten
apps, a full screen at a badly timed moment came up 0.27 times a day at an hour and
0.44 times at half an hour, and the price is that fewer fresh decisions get the full
screen (46 % against 59 % with three apps). Playing one of the owners' own exports
through the same rules would settle it.

### Looked into: noticing that an app was only just left

Better than a clock would be to know that somebody was in the app a moment ago. iOS
tells an app nothing about unlocking or picking up the phone, up to 27.3. "Is Closed"
automations could tell us, but people would have to set up at least one more, and Apple
changed what counts as closed twice since July. Not now.

### Open: silence for quick returns

In the same model the notification comes about 32 times a day, 21 of them within ten
minutes of the last open of the same app. Staying silent there would leave about 11. It
is a small change and an owner's decision, because it gives up asking.

## The Reflection Screen Without a Close Button

The X is gone. Swiping up is how people leave, and it now means it: **a question
nobody touched closes when they leave**, and one with words in it saves them and
waits. Before, the question was still standing the next time they opened Impulse
Mirror, and its only way out led to the app they had walked away from.

What the X used to do in each state is now a named button in one place
(`ReflectionExits`, a plain value a test can walk): Skip & Open, Skip, Cancel, Save
Reflection, and on the confirmation Open or Done. The empty part of the screen starts
typing when it is tapped.

- The question closes in the background, so the card in the app switcher is blank
  until they return.
- After a successful open the question stays until the other app has really come
  forward. If it does not, the note about it is still there to read.
- "Write a Reflection" no longer arms the 20 seconds. It used to swallow a real open
  that came right after it.
- Words that are slow to be written down no longer hold anybody up. After three seconds
  Open and Done are there, and the words are saved when they arrive.
- At the largest text sizes the words scroll and every button stays on the screen.
- Leaving starts the 20 seconds, so going into the app next is still the same reach. A
  question somebody finds again hours later does not: opening the app then is a new one.
- The phone stays lit for the first two minutes of a question (`StayLit`), also when a
  recording ends in between. Untouched, an iPhone locks itself after as little as thirty
  seconds, that counts as leaving, and somebody still thinking would find the question
  gone.
- Two automations for one app, as after removing a mirror and adding it again, bring up
  one question and count once.
- "See your mirror" leads to the mirror. Before, when one of its own pages was open
  below the question (its entries, its cooldown, its guide), that page stayed on top.
  The entries are read again when a question over them ends.
- On the Mac the panel stays in front until it is answered, skipped or closed. Its close
  button starts the 20 seconds, or the question would be back at once.

## A Notification People Answer

With the cooldown the notification comes far more often, so answering it has to be
easy. A tap used to open an almost empty page with a microphone. Now **it opens on
the answers**: the question from the banner with its five reasons, then
whether it was on purpose, then how it felt. Speaking and typing are one swipe away,
and one answer is enough, since leaving saves it.

The sentences are word for word those of the intercept's drawer, so one reason counts
as the same reason wherever it was given. For a mirror that is no app, the buttons say
"reach" where they said "open".

Words already on a reach are never lost: an empty field leaves them, and new words go
after them.

Three older faults came up with it, on every version of iOS, and are cured:

- Somebody who answered and went straight back to the app was counted twice and asked
  again. The 20 seconds now begin when they leave, up to an hour after the app was
  opened: people answer from inside the app, and may have been in there for a while.
- A question left half answered, and then a tap on another app's notification: the new
  headline stood over the old answer, and saving put it on the old reach. Each question
  is a screen of its own now.
- Words still being written down from speech when the next question came were lost, and
  so were those of somebody who left while it was going on, if iOS stopped the app first.
  They go to the reach they were spoken for, and `ExtraTime` asks iOS for the time that
  takes. It gives about half a minute. A long recording may outlast that, and so may the
  first one on a phone, which waits for iOS to load its speech model. If iOS ends the app
  while it waits, those words are still lost. So may be those of somebody who locks the
  phone at once, if writing them down takes longer than about ten seconds: the recording
  has complete file protection, and iOS closes such files to a locked phone. The cure
  would be to keep the recording with its reach and write it down at the next start.

### Looked into: more on the notification itself

A line that explains how to answer, and buttons under a long press, were drawn and
left out. The owners cut such a line in August, and 0087 made the reply field the only
action on purpose.

The question in the Dynamic Island works as a prototype in the simulator. Whether iOS
27 lets an automation start it needs one real phone. Something to try without any new
code: iPhone Settings > Apps > Impulse Mirror > Notifications > Banner Style >
Persistent keeps the question up until it is swiped away.

## The Overview

One page across all apps, from a row under the mirrors, and from every mirror for that
app alone. Day, week, month, year or two dates of one's own; back and forward; one app
or all of them; the hours of the day they fell in; the reflections of that stretch
underneath.

- **Sentences before numbers.** The headline says how often, and a second sentence
  compares, but only finished stretches, only when both were watched from start to
  end, and in percent only from ten reaches up.
- **A day nobody watched is blank, not zero** (0077). A removed app keeps its history,
  and this is where it can be read. After the last mirror is gone, the empty home still
  leads here.
- **Counted once.** `MirrorStats.uncounted` says what a reach is, so the page and the
  home cannot disagree.
- **Dates of one's own** open on the last thirty days. A bar is a day for up to 31 of
  them, a week for up to 26, and a month beyond that. A week or a month that the dates
  cut short is drawn faint and explained in a line, and so is one that was not watched
  from start to end, like the month somebody installed the app in, or the one a year is
  in the middle of: fewer days to reach on is not fewer reaches.
- **The hours are named only when they stand out:** ten reaches more than any other
  three hours, and half as many again. Some three hours are always the heaviest.
- The row at the end opens the export drawer, through the same `ExportDoor` as Settings.
  It hands over the whole log and not the dates on screen. A question from outside
  calls it off, and so does leaving the page, also while the app lock is still asking.
- With a mirror among them that somebody named, the page says "mirrors" and "something"
  where it says "apps" otherwise, as the home does. When a removed mirror and one on the
  list have the same name, the removed one says so.
- The hours do not move when the dates change. iOS stopped their movement halfway while
  the calendar was open and left it there, with bars as high as nobody's count.
- iOS gives a new date field the width of today's date and keeps it, so a wider date fell
  back to "11/30/26" beside "Dec 29, 2026". `DayField` makes iOS measure once more.
- iOS 26 gives the top bar the look of what scrolls behind it. The black bars of the
  chart turned it dark for most of a second, with the title and the clock in white.
  `steadyTopBar` gives it a hard edge, and it stays as light or as dark as the page.
- It counts again a second after a question or a trip to another app, not at once. A
  year takes a moment to read, and that moment would delay the question or the app.
- Behind the app lock, like every page that shows words.
- No `@Query`: the home and the mirror keep live ones underneath, and two on the same
  model across a push hang the app.

## The Export Explains Itself (schema 9)

Five readers, assistants of different sizes who knew nothing about the app, were
given the schema 8 file of a made-up log and asked questions with known answers. The numbers came
out right. The story did not: `intercepted: false` read as "stopped", a blank
answer as "turned back", a zero as "did not open it".

The fix is not a document next to the file, because nobody sends that along. **The
file starts with `aboutThisFile`**: what it is, what is *not* recorded, and what
each word means, in sentences. `whatThisIs` and `notRecorded` come first, since
they carry the mistakes people make.

- Plain names: `asked` / `answered` / `not asked` in place of `intercepted`,
  `reflectionEntry` for `inputMethod`, times in the person's own time zone.
- `totals`, `apps`, `months` and `days` are sums that are ready to use, added up
  from the same list they stand beside. `assertAddsUp` in `ReflectionsExportTests`
  holds every file a test writes to it.
- `reaches` holds reaches and nothing else. Journal entries and after-closing
  notes moved to `otherNotes`, so the `counted` column is no longer needed.
- One entry per line instead of pretty-printing. That reverses 0093's "pretty
  printing stays": a line per entry is as readable, and the file is about half
  the size, which matters once it is pasted into something with a limit.

**This breaks readers of the old names.** `schemaVersion` says so, and the lab
reads every version that has one.

Five fresh readers then got the file the app itself writes, from the same made-up
log. Every number was right, and none of them claimed the person had stopped
themselves.

## Ask an AI About It

One button in the export drawer. It hands an assistant the log as text with a
question in front: a chart per week, when, which reasons, one question back.

**Text and not the file**, for two reasons. No iPhone app can hand Claude or
ChatGPT a file together with a question, choose the assistant, or press Send;
both do accept text from the share sheet. And a free assistant reads only so much
at once (ChatGPT's about 27,000 tokens), which a few months of the full file
exceed. So `AskText` keeps the whole message within 30,000 bytes. The sums always
cover everything. The dated lists leave out the oldest entries first and say how
many. Before sharing, the drawer warns that the summary can still quote older
answers given more than once. If the tables themselves overflow, the message
drops the repeated answers, then combines mirrors, keeping at least the totals.

It is written from the rows the export has just written, in the same pass, so the
two cannot disagree. `AskTextTests` holds one against the other.

"Copy the text instead" is there for a second reason too. Two people have reported
that after sharing to ChatGPT or Claude, the app they came from ignores touches
until it is relaunched (iOS 26.6 and 27). Copying avoids the share sheet. The copy
is cleared from the iPhone after ten minutes. Until then the person's other Apple
devices nearby can get it, on purpose: that is how it reaches the assistant on a Mac.

## Asking for a Review

Apple's own prompt (`requestReview`), which iOS shows at most three times a year
and which never says whether it was shown or answered.

**It never appears on the way to another app.** This is Chris's rule, and it is
enforced where a visit begins, not where the prompt is asked for: `Visit` knows
whether the person opened Impulse Mirror themselves.

- **An automation, a link or one of our notifications brought them.** That stays
  true through a locked phone and even a restart of the app, because an unlock looks
  the same to us as opening it. It ends once they are known to have been elsewhere:
  we sent them on to an app, or our automation ran behind one.
- **A question or a hand-off came up in a visit of their own.** That spoils this
  visit and no other.

Inside such a visit it waits for a quiet moment: they come back to the home from a
page they opened, and the home stays calm for a second and a half. It takes 30
reaches on at least 7 different days first, 120 days between two requests, and
never two for one version. It also stays away for a day after an app would not
open, a mirror was removed or a pause was set. Reaches that began with an
interception do count towards the 30; they are what using this app looks like. All
numbers are in `AppStoreReview.swift`.

iOS leaves an unanswered prompt standing, and it would still be there the next time
an automation brings the app forward. So it is hidden while the app is away, and
taken down before any question of ours can show. Both use public calls, but Apple
documents no way to withdraw the prompt. That part is `StandingPrompt`, and it can go
without touching the rest.

One hole that cannot be closed: a shortcut somebody built with Apple's "Open App"
action looks to us exactly like the icon.

## Notes for Review

To add to the notes for the next submission, since 2.3.1(a) wants every new feature
named:

> **Setup guide.** On iOS 27 its steps show the new Shortcuts app, where an automation is
> part of a shortcut. On iOS 26 and earlier they show the Automation tab, as before.
>
> **Cooldown.** After our screen has opened in front of an app, it does not open for that
> app again for an hour. In between, the app opens as usual and a notification asks the
> question instead. With notifications off nothing appears, and the opening is still
> counted. To see our screen each time, set Settings > Cooldown to Every time. Opening an
> app twice within 20 seconds counts once.
>
> **Reflection screen.** It has no close button any more. Skip & Open leads on to the app,
> and swiping up leaves it.
>
> **Notifications.** Tapping one opens the same question with answers to choose from.
>
> **Overview.** A row under the mirrors on the home screen. It shows how often the person
> reached for their apps in a day, a week, a month, a year or between two dates, from the
> log on the device.
>
> **Name your own mirror.** In Add a Mirror, for something we do not list, such as a
> console game or a book. The person counts it themselves with I'm Reaching for It on its
> page. If it is an app, they can connect it in Shortcuts like the others.
>
> **Chrome and Safari** can have a mirror like any other app. We only open them afterwards
> and see nothing of what is done in them.
>
> **Ask an AI About It.** Settings > Export your data. It opens the standard iOS share
> sheet with one plain text message made on the device from the person's own log: a
> question; the apps they track or have tracked, and when; how often, at what hours and
> on which weekdays they reached for them; and the reasons and notes they wrote, as many
> as fit. The person picks the receiving app, for example Claude or ChatGPT, and sends it
> there. The note above the button says who gets the text and that their own words are in
> it. "Copy the text instead" puts the same text on the clipboard, which we clear after
> ten minutes. The feature makes no network request and we receive nothing.
>
> **Rating.** Apple's own prompt, after at least 30 openings on at least 7 days, and only
> while the person is in Impulse Mirror because they opened it themselves.

On the Mac the text can only be copied. The App Store privacy label does not change.

## Open Decisions

For the owners. The app works as described with none of them made.

- [ ] Stay silent when an app is opened again within ten minutes, instead of notifying
      (see The Cooldown)
- [ ] Is an hour the right default? Thirty minutes is one tap away in the same list.
- [ ] The review prompt stays away after an automation until they are known to have been
      in another app. Somebody who always turns back is never asked. Counting a return
      from the home screen as their own visit would be one line in `Visit.init`.
- [ ] The question in the Dynamic Island, once it has run on a phone with iOS 27
- [ ] A shared shortcut for iOS 27 that brings the automation along, same condition

## Implementation Checklist

- [x] A setup guide for iOS 27, with the old one kept for iOS 26 and earlier
- [x] The guide outlives a trip to Shortcuts, and an opened step stays in sight
- [x] iOS 17: started by Shortcuts, the two frozen taps, the keyboard over the guide
- [x] Chrome and Safari in the catalog, on the device and in the research corpus
- [x] Mirrors people name themselves
- [x] The cooldown, its setting, its card and its words
- [x] The reflection screen without a close button; a tap on the empty part types
- [x] A tap on the notification lands on answers
- [x] The Overview, with dates of one's own, the hours, and a way to the export
- [x] The export, schema 9, and "Ask an AI About It"
- [x] Apple's review prompt
- [x] Support page, FAQ, privacy policy, terms, launch checklist, CLAUDE.md
- [ ] Try `googlechrome://` and `x-web-search://` on an iPhone and write the date into
      `SchemeRegistry` (one test stays red until then, on purpose). Safari's cannot be
      judged from a page that is open in Safari: use the app, or an Open URLs action.
      **Until it is done** the commit hook refuses every commit that touches the app, and
      App CI stops before the one step that builds Release. `AM_SKIP_HOOK=1` gets past
      the hook, and past its server and lab checks with it.
- [ ] Raise `MARKETING_VERSION` in `project.yml` before the build for the App Store
- [ ] Put the day of publishing into `privacy.md` and `terms.md`. The website goes live
      as soon as it reaches `main`, before the app is through review.
- [ ] Paste the Notes for Review
- [ ] After the merge, look at Railway: the desk waits for CI, so a red test may keep this
      change (migration 0009, two app codes for the parked research) from being deployed

## Validation Checklist

Needs a phone, because no simulator runs an automation or other people's apps. The first
four matter most.

What could be run without one was: on iOS 17.5 the action itself, started from Apple's
own Shortcuts editor. The question, Safari, a quiet open during the cooldown, the card
about it, the permission, the notification, its answers and the count all came as
described. From iOS 18 on, the simulators hand the action an empty App field, with the
App Store version as well, and it ends at "Setup Incomplete".

It was built with Xcode 27.3, and GitHub's machines have 26.6. The app, Debug and
Release, and all of the tests therefore went through Swift 6.2 with the 26.0 SDK as
well, which is older still. That turned up one line in a test only the newer one takes.

- [ ] **iOS 27: walk the guide** from Add a Mirror to the end of the test. Does "Open
      Shortcuts" still end on a new shortcut after Apple's "What's New" sheet? Does every
      name in the steps stand on the screen it describes?
- [ ] **The cooldown for real**: with notifications on, open an app with a Standard mirror
      twice within an hour, half a minute apart or more (20 seconds count as one reach).
      The screen comes the first time, a notification the second, and both are counted.
- [ ] **Leaving**: on the reflection screen swipe up without an answer, then open Impulse
      Mirror. The question is gone. The same with a few words typed: the question is still
      there with them, and they are in the journal already.
- [ ] **The review prompt never comes between two apps.** TestFlight shows nothing; a
      debug build with `-previewAppStoreReview` does.
- [ ] Tap the notification, choose one answer, leave. It is in the journal.
- [ ] Speak an answer and swipe up in the middle of it. A minute later the words are in
      the journal.
- [ ] Share to Claude and to ChatGPT. Does all of the text arrive, and does it wait for
      Send? Then go back, ten times: does Impulse Mirror still react to touches?
- [ ] Name a mirror, connect it to an app in Shortcuts, run the guide's test
- [ ] Safari with a page open: open it, then Skip & Open. An empty tab is expected. Does
      the small "Safari" at the top left lead back to the page? Does the address still
      open Safari when another browser is the default?
- [ ] On an iPhone with iOS 17, if there is one: end Impulse Mirror in the app switcher
      and open an app with a mirror. The question comes.
- [ ] VoiceOver through the reflection screen, now that no button closes it
- [ ] The Mac app: opening a tracked app brings up the panel, and after its close button
      the same app does not ask again at once

## Seen in Passing, Left Alone

Not part of the call, and not changed here.

- The app has no link to its own privacy policy yet, and guideline 5.1.1(i) asks for
  one. `Legal.privacy` is there for it.
- `scripts/upload-dsyms.sh` uploads debug files to Sentry on every local build of either
  app, Debug too. `SENTRY_DISABLE_AUTO_UPLOAD=true` stops it.
- `server/scripts/verify-corpus.sh` has been red since migration 0004: its test rows have
  no category. No CI job runs it. `verify-migrate.sh` passes with 0009, and a database
  built from all ten migrations takes `chrome` and `safari` and refuses other names.
- The Mac's app picker never opens an observation window (0077), so its apps have no
  covered days.
- On the Mac the export drawer stays open when another app comes forward, with the app
  lock on too. The iPhone closes it.
- The weekly review (0086, not offered) still tells its writer that the question comes at
  every reach: `review-prompt-v11.txt`. With the cooldown, a reach without a reason can
  also be one nobody was asked about.
- A mirror keeps the address it was made with. Correcting one in the catalog does not
  reach the mirrors people already have.
- On iOS 17 a store from the first days of 0090 (internal builds of August 28 to
  September 7) cannot be migrated: the app sets it aside and starts empty.
  `testV4StoreGainsStylesWithoutTouchingExistingMirrors` is red there, with this change or
  without it. No public version ever had such a store.
- `testAddScreenPresentationResolvesNoSymbols` times the first look at the add screen
  against the next one and wants twice as long. On iOS 17 the first one is quick, so it is
  often red there, with this change or without it. On iOS 26 it is three to four times.
  Its other trouble is cured here: it failed now and then on GitHub's machines, on `main`
  too, when one of them stood still for seconds. It takes the fastest of five looks now.
- The names in the style picker are cut at the largest text sizes, although the comment
  above them says they wrap.
- The last line of Settings says "prototype v0", in the App Store version too.
- A tap on the notification shows the app's home for most of a second before the question
  slides up. `ScenePresenter` waits for the app to be active, and then another 0.4 s.

## References

- 0084: the connect screen the guide stands on; 0092: iCloud links before iOS 27
- 0045, 0054: what a reach is, and what is deliberately not kept
- 0059, 0065: the catalog as the ceiling, which named mirrors lift
- 0067, 0090: pausing one app, and the three styles
- 0077: observation windows, which the overview's gaps rest on
- 0091: frozen catalog keys
- 0093: the export this one renames
