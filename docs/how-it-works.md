# How Quackline works

Quackline is one Mac app with no server. It runs `gh api`, keeps what GitHub answered, and draws it.

## What it asks

| Request | How often | For |
| --- | --- | --- |
| `user/repos` | Every half hour, when the list is needed | The repositories you can pick |
| `repos/…/actions/runs` | Every refresh; once a minute for a quiet repository | What runs, waits and has finished |
| `repos/…/actions/runs/…/jobs` | Every 40 seconds for each open run | The jobs, their step and their runner's labels |
| `repos/…/actions/runners` | Every minute | Which self-hosted runners are online |

It refreshes every 30 seconds while the window shows jobs, every minute otherwise, and not at all
while the screen sleeps or is locked.

Every request carries the mark (`ETag`) of the last answer. When nothing has changed GitHub says
only that, and does not count the request. When less than a fifth of the hourly limit is left,
Quackline waits until the hour is over and says so.

Your token stays with `gh`. Quackline does not read it. The answers are kept in
`~/Library/Caches/io.github.lethrinus.quackline`, so that the window is not empty at the next start.

## How it guesses the time

For each job, Quackline looks at the last three runs of its workflow that succeeded and takes the
middle one of their lengths. It looks again every six hours. A job never seen to finish counts as
four minutes, and has a dashed edge.

The queue is then played forward:

1. Each online runner of the repository is a place that takes one job at a time.
2. A running job holds its place until its usual length has passed.
3. Each waiting job, oldest first, goes to the place that is free first.

Jobs on GitHub's own machines do not wait for each other, so they start at once in the drawing. A job
is on your own runner when one of its labels is `self-hosted`, or when none of them begins with
`ubuntu`, `windows` or `macos`.

What Quackline cannot know: runners shared by a whole organization, and jobs of repositories you do
not watch that use the same machine. With those, the real wait can be longer than the drawn one.

## The duck

`Drawing.swift` holds the birds as rows of letters, one letter for each dot. `Flock.swift` moves them
with Core Animation in a clear window on the edge of the main one, or over the menu bar. macOS lets
clicks through where a window is clear, so only the birds catch them; over the menu bar the ducklings
have a second window that catches none. For the flight between the two places there is a third one,
only as large as the way. The app itself wakes only every few seconds, to choose what they do next.

## The window

SwiftUI knows at once how large the window's new content will be. `Glide.swift` then takes the window
there one picture of the display at a time, on the same curve that SwiftUI moves the content on, and
the birds' window follows each step, so that the duck rides along.

`Spot.swift` keeps where the person left the window: the display, by an identity that survives
unplugging, and how far the window's corner is from that display's. Only a move by the person counts.
macOS says when displays are about to change; what moves then is its doing, and a second after the last
change the window goes back to its display if that is there.
