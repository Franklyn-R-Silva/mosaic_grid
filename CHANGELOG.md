# Changelog

<!-- Add upcoming changes under a new "## Unreleased" heading. -->

## 0.2.0

### New features

- Items inserted or removed above the view no longer move it: with
  `findItemIndexCallback`, or keyed `children`, the first visible keyed tile
  stays where it is. **Apps that already pass the callback get this without a
  change.** If yours moves the scroll offset itself after inserting items,
  remove that code. At offset 0 nothing is held, as before: to start a replaced
  list at the top, call `scrollController.jumpTo(0)` when replacing it. (#50)
- `MosaicGrid` takes `cacheExtent`, `hitTestBehavior` and
  `semanticChildCount`, as `GridView` does, and forwards them to its scroll
  view. (#51)

### Fixes

- `jumpToIndex` and `animateToIndex` work again while the grid is still
  flinging, or being dragged, when they are called. Since 0.1.8 they did
  nothing then. (#43)
- A mouse wheel, or a drag that has already ended, stops a jump whose target
  is still being measured, as a drag in progress did. (#43)
- `onEndReached` no longer fires far from the end because the extent of the
  items not measured yet was estimated too short. (#44)
- A rebuild reads `columnSpan` again even if it is the same function, such as
  a top-level or static one. (#45)

### Performance

- A tile that changes size no longer makes the grid forget, and build again,
  the items it had measured after it. The scroll extent stays exact too. (#48)
- A grid under a `PageStorageKey` that is removed and comes back, such as a tab
  without keep-alive, shows its tiles in the first frame. It was blank while it
  measured again every item up to the restored offset. (#49)

### Example

- The price row of the catalog's cards no longer overflows with large text.
- The example has tests, which CI runs.

### Documentation

- `onEndReached` warns against `shrinkWrap` inside another scroll view, which
  loads every page at once. (#46)
- The README says that masonry keeps many tiles built while a very tall one is
  in view.

### Tests

- Tests for behavior that could break unnoticed: keyed reordering, horizontal
  jumps, index errors, forwarded parameters and more. (#47)

### CI

- A release fails before publishing if the CHANGELOG has no section for it.

## 0.1.8

### Fixes

Found by the bug hunt of #40.

- `jumpToIndex` and `animateToIndex` keep the item clear of pinned slivers
  before the grid, such as a pinned `SliverAppBar`, instead of placing it
  under them.
- They reach the item of a grid placed before the `center` sliver of a
  `CustomScrollView` instead of scrolling the other way.
- A header, footer or padding that comes or goes while a jump is pending no
  longer cancels the jump.
- A drag while the grid is still measuring its way to a far item stops the
  jump, as a drag during the animation already did.
- `jumpToIndex(n)` right after a `setState` that grows the list to `n + 1`
  items reaches the new item instead of failing with a `RangeError`.
- `animateToIndex(duration: Duration.zero)` jumps instead of failing an
  assert in debug builds.
- Tiles on screen keep their state while a far `jumpToIndex` or
  `animateToIndex` measures its way to the target, instead of being built
  again in every frame it spends measuring.
- A quick scroll down after scrolling up keeps the tiles on screen with any
  column count; with 12 columns the grid used to build them again.
- A tile that changes size while the whole grid is above the view, still in
  its cache, no longer moves the slivers after the grid.
- Tiles that shrink a lot at once, after the grid gets much wider, no longer
  exceed the viewport's layout cycle limit (a `FlutterError` in debug).
- A `shrinkWrap` grid in an unbounded parent has its full height in the
  first frame instead of an estimate.
- In masonry, spanning tiles that leave a column empty for good — every
  tile two of three columns wide — no longer make the grid measure the
  whole list, a slice per frame.
- In rows, a row closed early for a wide tile takes that tile when it comes
  back narrower even if the row is taller than the cache. The 0.1.6 fix
  missed this case.
- `MosaicColumns.minExtent(...).resolve` and `maxExtent(...).resolve`
  return a count for an unbounded extent (the cap of `minExtent`, or 1)
  instead of throwing.
- An exception in `itemBuilder` shows one error tile and reports that
  exception, instead of also breaking the layout of the whole grid.
- Raising `endReachedThreshold` while the view already sits within the new
  threshold fires `onEndReached`.
- The header and footer of `MosaicGrid` keep their state when `padding`
  switches between `null` and a value.

### Example

- The gallery gives each page its own `PrimaryScrollController`. On phones
  the three pages' scroll views all attached to the route's one, so Page Up
  and Page Down threw "more than one ScrollPosition is attached".
- The playground keeps the grid and its scroll position when the window
  crosses 840 px.

### Docs

- The README marks `findItemIndexCallback` as a `.builder` parameter; the
  `children:` constructors do not take it.
- The README and the `MosaicController` dartdoc say that a pinned app bar is
  taken into account, that the controller scrolls only the grid's own
  scroll view (not an outer one around a `shrinkWrap` grid), and that in
  masonry with several columns a tile above the view that changes size
  holds only the tile at the top of the view still.

## 0.1.7

The library behaves exactly as in 0.1.6. This release adds a scroll
benchmark, readies the test suite for Flutter 3.52 and renews the README.

### Example

- A scroll benchmark, `example/integration_test/scroll_benchmark_test.dart`,
  compares frame build and raster times of a fixed-ratio `GridView` with
  `MosaicGrid` in rows and in masonry, 10,000 cards each, in profile mode on
  a device or a desktop. How to run it is at the top of the file. (#5)
- The media capture script renders the README banner and the text-size GIF.

### Docs

- The README opens with a banner, shows `GridView` and `MosaicGrid` side by
  side while the system text size grows from 100% to 150%, and has a
  Performance section with the benchmark's numbers: frame build times
  0.1–0.3 ms above `GridView`'s on average, the same or less at the 99th
  percentile.
- The window-resize GIF no longer shows the catalog jumping back to the top
  as the window crosses 720 px, an example bug fixed in 0.1.6.

### Tests

- The tests that count which tiles are built pin the cache extent at 250 px.
  Flutter 3.52 makes the default a fraction of the viewport, which failed
  one of them on beta and left two others passing without testing what they
  describe.

### CI

- The test job fails when line coverage of `lib/` drops below 85%. (#33)

## 0.1.6

### Fixes

- Tiles on screen keep their state — text being typed, an expanded section,
  a playing animation — where the grid used to build them again from
  scratch: when a tile changes size after a row that a wide tile did not fit
  in, when the column count changes while scrolled down, and on a quick
  scroll down (a mouse wheel notch, a fast fling) after scrolling back up.
- A header, footer or padding that comes and goes —
  `footer: hasMore ? const LoadingRow() : null` — no longer rebuilds the
  whole grid and forgets every position it had measured.
- In `MosaicLayout.rows`, a row closed early for a wide tile takes that tile
  after all if it comes back narrower (`columnSpan` changed, or the item was
  replaced) instead of leaving a column empty for good.
- A sliver after the grid no longer moves up over it when the top of the
  view sits in a row gap wider than the cache extent, or while a long jump
  is still being measured.
- `onEndReached` fires again for a list emptied and refilled to the same
  length, such as a pull-to-refresh whose first page is as long as before.
- A newer `jumpToIndex` or `animateToIndex` wins over one still in flight
  instead of being undone by it.
- `MosaicColumns.minExtent` and `MosaicColumns.maxExtent` give the right
  count at a width the tiles fill exactly, which floating-point rounding
  used to put one column off (`minExtent(120)` with a 2.4 gap at 364.8).
- Children that stop asking to be kept alive are released even while the
  grid has no tile in view.

### Example

- The gallery keeps each page's state when the window crosses 720 px.
- The media capture script loads the SDK fonts on case-sensitive file
  systems, and `tool/build_media.py` stops on a capture that did not finish
  instead of building a cut-short GIF.

### Docs

- The README and `llms.txt` open with what the package is next to
  `GridView`: a grid whose tiles size themselves, in aligned rows or
  masonry.

### Tests

- Grids of tappable cards meet Flutter's accessibility guidelines: tap
  target size, labelled tap targets and text contrast.

## 0.1.5

### Fixes

- `onEndReached` fires when it is set while the view already sits near the
  end. A callback gated on a flag — `isOnline ? loadMore : null` — that came
  back with the same `itemCount` was never called until the user scrolled,
  because nothing else told the grid to look at the end again. A page that
  already fired for this `itemCount` is still not asked for twice.
- `MosaicGrid` rejects a negative `columnGap`, `rowGap` or
  `endReachedThreshold` in debug builds, at the line that passes it. A
  negative gap used to fail inside the package, and a negative threshold
  silently kept `onEndReached` from ever firing.

### Docs

- `SliverMosaicGrid` and `MosaicController` have code examples in the API
  reference: the grid in a `CustomScrollView` after a `SliverAppBar`, and a
  jump to an item.

### Tests

- The default padding of `MosaicGrid` — the `MediaQuery` padding along the
  scroll axis, the cross-axis padding handed to the tiles — is covered for
  both axes.

## 0.1.4

No changes to the package code: this release brings the new README to
pub.dev.

### Docs

- A live demo runs at https://franklyn-r-silva.github.io/mosaic_grid/, linked
  from the top of the README.
- New contributor docs: how to build, test and send a change, how to report a
  vulnerability, and issue and pull request templates.

### Maintenance

- Releases are now published to pub.dev by GitHub Actions when a version tag
  is pushed, with the GitHub Release notes taken from this changelog.
- The example silences the deprecation of `package:flutter/material.dart`
  (deprecated since Flutter 3.47), because it still supports Flutter 3.32.
  The package itself does not import Material.

## 0.1.3

### Fixes

- A tile shorter than its row — stretched to the row's height, the default
  fit — that then grows no longer overflows. When a section inside it opened,
  an image loaded or its text changed, the row kept its old height and the
  tile was squeezed into it ("A RenderFlex overflowed by … pixels"). The row
  now grows, as it already did when the tallest tile of the row grew.
- In the rows layout, a tile whose `columnSpan` shrinks moves back into the
  row before it when it fits there now. It stayed at the start of the next
  row and left a gap: a card made wide and then narrow again never returned
  to its place.

### Docs

- `MosaicController.jumpToIndex` and `animateToIndex` state that an index
  outside the grid completes them with a `RangeError`.

## 0.1.2

### Fixes

- Changing the column count, the row gap or the layout no longer freezes the
  app when the grid is scrolled far down. Every item above the view was built
  and measured again in that one frame — close to a second for 20,000 plain
  tiles, more with real cards — when a phone rotated or a window was resized
  across a column breakpoint. The grid now places those items from the sizes
  it already recorded. With new column widths, each tile above is measured
  again as it scrolls back into view, and the view stays still while that
  happens.
- A grid that replaces another one with the same `MosaicController` — a new
  `key`, an `AnimatedSwitcher` — no longer fails in debug builds with
  "A MosaicController can only drive one grid at a time", which turned the
  whole grid into an error widget. The new grid mounts before the old one is
  disposed; the controller now drives the newer one.
- A drag during `animateToIndex` stops it. The grid used to pull the view
  back to the item as soon as the user let go.

### Docs

- `MosaicController` has a documented constructor.

## 0.1.1

### Fixes

- `onEndReached` fires again when a new page arrives and still does not fill
  the viewport. Only the first page was checked: with nothing to scroll, no
  scroll metric changed, no notification came, and the page after it was
  never asked for.
- `onEndReached` no longer stays silent after the list is replaced by another
  one of the same length, such as the first page of a new search. It fired at
  most once per `itemCount` and never re-armed; now scrolling away from the end
  and back re-arms it.

### Added

- `MosaicGrid.endReachedKey` — what the items were loaded for (a search term, a
  filter). When it changes, the grid forgets that `onEndReached` already fired
  and checks the end again: the fix for a list replaced in place while the view
  stays at the end, which no scroll or change of `itemCount` reveals.

## 0.1.0

First release.

### Layouts

- `MosaicLayout.rows` — tiles fill rows from the start edge, and every row is
  as tall as its tallest tile. `MosaicRowFit` decides what shorter tiles do:
  `stretch` (the default), `start`, `center` or `end`.
- `MosaicLayout.masonry` — every tile keeps its height and drops into the
  column that ends first.
- `columnSpan` — tiles spanning several columns, in both layouts, built lazily.

### Columns

- `MosaicColumns.count`, `MosaicColumns.minExtent` (with an optional
  `maxCount`) and `MosaicColumns.maxExtent`, resolved from the grid's own
  cross-axis extent on every layout.

### Widgets

- `MosaicGrid` — a scroll view with `header`, `footer`, `onEndReached` (at most
  once per `itemCount`) and every usual scroll view option.
- `SliverMosaicGrid` — the same grid as a sliver, for `CustomScrollView`.
- `MosaicController` — `jumpToIndex` and `animateToIndex`, with `alignment`,
  exact even for items never built.

### Behaviour

- Positions come from a ledger recorded in index order from the first item,
  so scrolling back up never drifts.
- Tiles already laid out are not laid out again while scrolling; stretched rows
  need no `IntrinsicHeight`.
- A tile above the viewport that changes size does not move the visible
  content, and neither does a change of column count.
- Measuring is time-sliced: a long jump (a scrollbar drag, a far `jumpTo`)
  fills in over a few frames instead of blocking one.
- Masonry lookups and re-flows stay logarithmic in the number of items, even
  when one column runs far longer than the others.
- Vertical and horizontal scrolling, right-to-left, keep-alives, semantics
  indexes and keyed reordering.
