<!-- markdownlint-disable MD024 -->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed

- Enforce response-wide placement count (16), aggregate decode, and shared generated-text budgets across selection responses; trailing placements over the cap are omitted and excess generated text is truncated (see `MIGRATING.md`)

## [2.3.0] - 2026-12-15

### Breaking Changes

- Bound remote image download size and pixel dimensions

### Added

- Expose the released version as RoktUX.version

### Fixed

- Share the offer's dropdown selection with a placement-level dropdown
- Bound expanded layout nodes during selection decoding
- Bound iOS auto-advance timing
- Avoid retaining unused gallery offer data
- Stop percentage widths regrowing wrap-content rows
- Bound expanded layout text payload size
- Bound DataImage image key length and matching work
- Validate rich-text link URL schemes
- Bound catalog item group decode and cache template scopes
- Bound progress indicator resolved text against placement budget
- Bound placeholder decode, slicing, and parsing work
- Clip embedded layouts to host slot bounds
- Bound aggregate remote image transfers and decoded cache
- Budget when predicates and cache placeholder evaluation
- Cap total remote image transfer duration
- Prevent percentage-height feedback loop in stretched and max-height columns
- Materialize bounded string in slicePrefix
- Bound image light/dark lengths and predicate work
- Restrict placeholder string coercion to scalar values
- Use UTF-8 views for inline image data-URI header checks

### Changed

- Document percentage-width sizing in wrapping rows
- Remove agent instruction files

## [2.2.1] - 2026-12-10

### Fixed

- Publish layout state once per layout transform
- Bound image carousel key matching and image lookup
- Keep image carousel state with its offer
- Bound placeholder expansion in one single pass and truncate instead of blanking
- Rebuild a combined collection only from its own offer's items

### Changed

- Add a version bump script for releases
- Remove Dependabot config from the private-source public mirrors
- Retire CocoaPods lint and publishing
- Drop CocoaPods steps from the README

## [2.2.0] - 2026-12-04

### Added

- Show the image gallery position as a counter ([#446](https://github.com/ROKT/rokt-ux-helper-ios/pull/446))
- Read grouped text and images as one item, and hide decorative images ([#445](https://github.com/ROKT/rokt-ux-helper-ios/pull/445))

### Fixed

- Bound catalog expansion by catalog item and image count ([#443](https://github.com/ROKT/rokt-ux-helper-ios/pull/443))
- Bound slot expansion across distribution nodes ([#442](https://github.com/ROKT/rokt-ux-helper-ios/pull/442))
- Skip HTML comments without copying the remaining text ([#435](https://github.com/ROKT/rokt-ux-helper-ios/pull/435))
- Bound inline base64 image size and dimensions ([#430](https://github.com/ROKT/rokt-ux-helper-ios/pull/430))

### Changed

- Pre-decode base64 images in AsyncImageView ([#439](https://github.com/ROKT/rokt-ux-helper-ios/pull/439))
- Hoist slot offers, cap slots and layout nodes ([#440](https://github.com/ROKT/rokt-ux-helper-ios/pull/440))
- Cache sorted global breakpoints in layout state ([#438](https://github.com/ROKT/rokt-ux-helper-ios/pull/438))
- Compute catalog dropdown options in linear time ([#437](https://github.com/ROKT/rokt-ux-helper-ios/pull/437))
- Create the release tag on the released commit ([#433](https://github.com/ROKT/rokt-ux-helper-ios/pull/433))
- Bump peter-evans/create-pull-request from 8.1.1 to 8.1.3 ([#429](https://github.com/ROKT/rokt-ux-helper-ios/pull/429))
- Drop the unused App token from Trunk Upgrade ([#432](https://github.com/ROKT/rokt-ux-helper-ios/pull/432))
- Restrict iOS helper Trunk maintenance permissions and pin plugin ([#431](https://github.com/ROKT/rokt-ux-helper-ios/pull/431))

## [2.1.6] - 2026-11-05

### Fixed

- Scale line height with Dynamic Type so lines don't overlap ([#427](https://github.com/ROKT/rokt-ux-helper-ios/pull/427))
- Keep HTML parsing linear and bound input length ([#426](https://github.com/ROKT/rokt-ux-helper-ios/pull/426))
- Keep percentage sizes and embedded height finite ([#425](https://github.com/ROKT/rokt-ux-helper-ios/pull/425))

### Changed

- Simplify release workflows and fix shell inputs ([#424](https://github.com/ROKT/rokt-ux-helper-ios/pull/424))
- Upgrade trunk ([#423](https://github.com/ROKT/rokt-ux-helper-ios/pull/423))
- Report combined test coverage on pull requests ([#422](https://github.com/ROKT/rokt-ux-helper-ios/pull/422))
- Remove Codecov ([#420](https://github.com/ROKT/rokt-ux-helper-ios/pull/420))
- Keep releases green when the CocoaPods trunk push fails ([#421](https://github.com/ROKT/rokt-ux-helper-ios/pull/421))

## [2.1.5] - 2026-10-26

### Fixed

- Present over stacked full-screen modals ([#418](https://github.com/ROKT/rokt-ux-helper-ios/pull/418))

### Changed

- Bump actions/create-github-app-token from 3.2.0 to 3.3.0 ([#416](https://github.com/ROKT/rokt-ux-helper-ios/pull/416))
- Bump github.com/pointfreeco/swift-snapshot-testing from 1.19.6 to 1.19.7 ([#417](https://github.com/ROKT/rokt-ux-helper-ios/pull/417))
- Bump actions/upload-artifact from 7.0.1 to 7.0.2 in /.github/composite_actions/run_xcodebuild_tests ([#413](https://github.com/ROKT/rokt-ux-helper-ios/pull/413))
- Bump futureware-tech/simulator-action from 5 to 6 in /.github/composite_actions/run_xcodebuild_tests ([#412](https://github.com/ROKT/rokt-ux-helper-ios/pull/412))
- Bump actions/upload-artifact from 7.0.1 to 7.0.2 ([#411](https://github.com/ROKT/rokt-ux-helper-ios/pull/411))
- Run publish jobs in the release environment ([#414](https://github.com/ROKT/rokt-ux-helper-ios/pull/414))

## [2.1.4] - 2026-10-06

### Fixed

- Route Rokt UX Helper diagnostics to native logging ([#409](https://github.com/ROKT/rokt-ux-helper-ios/pull/409))
- Report each missing font family once per layout ([#408](https://github.com/ROKT/rokt-ux-helper-ios/pull/408))
- Warn on misnested or stray closing tags ([#406](https://github.com/ROKT/rokt-ux-helper-ios/pull/406))

### Changed

- Bump github.com/nalexn/viewinspector from 0.10.3 to 0.10.5 ([#407](https://github.com/ROKT/rokt-ux-helper-ios/pull/407))

## [2.1.3] - 2026-10-02

### Fixed

- Render link spacing and case transforms correctly ([#404](https://github.com/ROKT/rokt-ux-helper-ios/pull/404))
- Keep a collapsed space outside the inline tag that follows it ([#403](https://github.com/ROKT/rokt-ux-helper-ios/pull/403))
- Bound the drag divisor and reject non-finite progress ([#400](https://github.com/ROKT/rokt-ux-helper-ios/pull/400))
- Treat an empty peek-through array as no peek-through ([#399](https://github.com/ROKT/rokt-ux-helper-ios/pull/399))
- Clamp the page index on every write ([#398](https://github.com/ROKT/rokt-ux-helper-ios/pull/398))
- Resolve a usable viewable-item count from any schema array ([#397](https://github.com/ROKT/rokt-ux-helper-ios/pull/397))
- Reject a distribution node reached from inside a slot variant ([#396](https://github.com/ROKT/rokt-ux-helper-ios/pull/396))
- Render nothing when an image gallery has no images ([#394](https://github.com/ROKT/rokt-ux-helper-ios/pull/394))
- Resolve STATE placeholders by token span, not by search ([#393](https://github.com/ROKT/rokt-ux-helper-ios/pull/393))
- Stop a node without own styles from trapping ([#392](https://github.com/ROKT/rokt-ux-helper-ios/pull/392))
- Stop a device-pay button without own styles from trapping ([#390](https://github.com/ROKT/rokt-ux-helper-ios/pull/390))
- Treat an unstringifiable placeholder value as unresolved ([#389](https://github.com/ROKT/rokt-ux-helper-ios/pull/389))
- Stop adjacent placeholders sharing a delimiter from trapping ([#384](https://github.com/ROKT/rokt-ux-helper-ios/pull/384))
- Pair data-URI markers in order before slicing the string ([#385](https://github.com/ROKT/rokt-ux-helper-ios/pull/385))
- Count pages from the breakpoint in effect ([#381](https://github.com/ROKT/rokt-ux-helper-ios/pull/381))
- Stop an authored length that is not a number from sizing the sheet ([#382](https://github.com/ROKT/rokt-ux-helper-ios/pull/382))
- Drop non-finite dropdown spacing before it reaches layout ([#379](https://github.com/ROKT/rokt-ux-helper-ios/pull/379))

### Changed

- Bump github.com/pointfreeco/swift-snapshot-testing from 1.19.4 to 1.19.6 ([#386](https://github.com/ROKT/rokt-ux-helper-ios/pull/386))
- Upgrade trunk ([#395](https://github.com/ROKT/rokt-ux-helper-ios/pull/395))
- Add a snapshot test for the drag-divisor fix's degenerate schemas ([#402](https://github.com/ROKT/rokt-ux-helper-ios/pull/402))
- Retarget nesting-depth tests at real production paths ([#388](https://github.com/ROKT/rokt-ux-helper-ios/pull/388))
- Cover frame_budget.py, fix real bugs, and surface it in pr-notify ([#387](https://github.com/ROKT/rokt-ux-helper-ios/pull/387))
- Fail the build when deep layouts outgrow the stack ([#378](https://github.com/ROKT/rokt-ux-helper-ios/pull/378))
- Resolve each style block in a frame that returns ([#377](https://github.com/ROKT/rokt-ux-helper-ios/pull/377))
- Recurse through two frames per level instead of six ([#376](https://github.com/ROKT/rokt-ux-helper-ios/pull/376))
- Build each layout node in its own stack frame ([#375](https://github.com/ROKT/rokt-ux-helper-ios/pull/375))
- Bump codecov/codecov-action from 7.0.0 to 7.1.1 in /.github/composite_actions/run_xcodebuild_tests ([#370](https://github.com/ROKT/rokt-ux-helper-ios/pull/370))

## [2.1.2] - 2026-09-23

### Fixed

- Transform nested layouts on a dedicated stack ([#372](https://github.com/ROKT/rokt-ux-helper-ios/pull/372))
- Restore full-width response buttons ([#373](https://github.com/ROKT/rokt-ux-helper-ios/pull/373))

### Changed

- Dispatch style merging through a StyleMergeable protocol ([#371](https://github.com/ROKT/rokt-ux-helper-ios/pull/371))
- Inherit org default PR template ([#368](https://github.com/ROKT/rokt-ux-helper-ios/pull/368))
- Bump actions/upload-artifact from 4.6.2 to 7.0.1 in /.github/composite_actions/run_xcodebuild_tests ([#367](https://github.com/ROKT/rokt-ux-helper-ios/pull/367))
- Bump futureware-tech/simulator-action from 4 to 5 in /.github/composite_actions/run_xcodebuild_tests ([#366](https://github.com/ROKT/rokt-ux-helper-ios/pull/366))
- Fix Codecov upload and scan composite actions in Dependabot ([#365](https://github.com/ROKT/rokt-ux-helper-ios/pull/365))
- Scope public-content PII review to authored material ([#363](https://github.com/ROKT/rokt-ux-helper-ios/pull/363))

## [2.1.1] - 2026-09-09

### Fixed

- Retry overlay and bottom sheet presentation ([#362](https://github.com/ROKT/rokt-ux-helper-ios/pull/362))
- Stop coverage post-processing flake from failing unit-test ([#361](https://github.com/ROKT/rokt-ux-helper-ios/pull/361))

### Changed

- Sanitise production-shaped values in demo/test fixtures ([#360](https://github.com/ROKT/rokt-ux-helper-ios/pull/360))

## [2.1.0] - 2026-09-08

### Added

- Present full-bleed bottom sheets from the SDK ([#355](https://github.com/ROKT/rokt-ux-helper-ios/pull/355))
- Integrate inline copy and product carousels ([#351](https://github.com/ROKT/rokt-ux-helper-ios/pull/351))
- Route product URLs and emit product events ([#348](https://github.com/ROKT/rokt-ux-helper-ios/pull/348))
- Render products in an independent carousel ([#350](https://github.com/ROKT/rokt-ux-helper-ios/pull/350))
- Preserve product response data and item context ([#347](https://github.com/ROKT/rokt-ux-helper-ios/pull/347))
- Add native inline text and character slicing ([#349](https://github.com/ROKT/rokt-ux-helper-ios/pull/349))
- Surface sessionId and separate no-offers from render failures ([#342](https://github.com/ROKT/rokt-ux-helper-ios/pull/342))

### Fixed

- Honor global expansion state ([#358](https://github.com/ROKT/rokt-ux-helper-ios/pull/358))
- Apply scroll container sizing to the viewport ([#345](https://github.com/ROKT/rokt-ux-helper-ios/pull/345))

### Changed

- Clarify native validation and public content rules ([#357](https://github.com/ROKT/rokt-ux-helper-ios/pull/357))
- Scope Trunk Check to the PR diff instead of the whole repo ([#354](https://github.com/ROKT/rokt-ux-helper-ios/pull/354))
- Upgrade trunk ([#353](https://github.com/ROKT/rokt-ux-helper-ios/pull/353))
- Trim AGENTS.md to the non-derivable core ([#352](https://github.com/ROKT/rokt-ux-helper-ios/pull/352))
- Bump trunk-io/trunk-action from 1.3.1 to 2.0.0 ([#346](https://github.com/ROKT/rokt-ux-helper-ios/pull/346))

## [2.0.0] - 2026-08-11

### Breaking Changes

- Make SelectResponse the canonical experience response ([#338](https://github.com/ROKT/rokt-ux-helper-ios/pull/338))

## [1.0.1] - 2026-08-10

### Added

- Include click destination URL metadata ([#334](https://github.com/ROKT/rokt-ux-helper-ios/pull/334))
- Populate interactionType on user_interaction objectData ([#333](https://github.com/ROKT/rokt-ux-helper-ios/pull/333))

### Fixed

- Publish the same rounded height that is applied ([#340](https://github.com/ROKT/rokt-ux-helper-ios/pull/340))
- Collapse HTML whitespace in parser ([#335](https://github.com/ROKT/rokt-ux-helper-ios/pull/335))

### Changed

- Bump actions/checkout from 6.0.3 to 7.0.1 ([#332](https://github.com/ROKT/rokt-ux-helper-ios/pull/332))
- Bump github.com/pointfreeco/swift-snapshot-testing from 1.19.2 to 1.19.4 ([#336](https://github.com/ROKT/rokt-ux-helper-ios/pull/336))
- Upgrade trunk ([#317](https://github.com/ROKT/rokt-ux-helper-ios/pull/317))

## [1.0.0] - 2026-07-16

### Fixed

- Make CocoaPods publish idempotent to avoid false failures ([#326](https://github.com/ROKT/rokt-ux-helper-ios/pull/326))

### Changed

- Feat!(transactions): add selection response models and trim public API ([#330](https://github.com/ROKT/rokt-ux-helper-ios/pull/330))

## [0.13.0] - 2026-07-02

### Added

- Emit DropDownItemSelected on catalog dropdown selection ([#319](https://github.com/ROKT/rokt-ux-helper-ios/pull/319))
- Emit OfferProgression on buy-now success ([#318](https://github.com/ROKT/rokt-ux-helper-ios/pull/318))

### Fixed

- Retryable Stripe Support ([#320](https://github.com/ROKT/rokt-ux-helper-ios/pull/320))
- Send user interaction signal ([#316](https://github.com/ROKT/rokt-ux-helper-ios/pull/316))

### Changed

- Support maintenance patch releases ([#314](https://github.com/ROKT/rokt-ux-helper-ios/pull/314))

## [0.12.3] - 2026-06-19

### Fixed

- Resolve top presenter through tab/nav/split stacks ([#312](https://github.com/ROKT/rokt-ux-helper-ios/pull/312))

## [0.12.2] - 2026-06-17

### Fixed

- Walk modal chain for detached key-window root ([#310](https://github.com/ROKT/rokt-ux-helper-ios/pull/310))

## [0.12.1] - 2026-06-16

### Fixed

- Guard Against 0 Height Preventing Dynamic Bottom Sheet From Appe… ([#307](https://github.com/ROKT/rokt-ux-helper-ios/pull/307))

## [0.12.0] - 2026-06-11

### Added

- Add pre-parsed experience rendering ([#303](https://github.com/ROKT/rokt-ux-helper-ios/pull/303))

### Changed

- Bump actions/checkout from 6.0.2 to 6.0.3 ([#300](https://github.com/ROKT/rokt-ux-helper-ios/pull/300))
- Bump actions/upload-artifact from 4.6.2 to 7.0.1 ([#301](https://github.com/ROKT/rokt-ux-helper-ios/pull/301))

## [0.11.0] - 2026-06-03

### Added

- Relax Codable→Decodable to unlock schema drop-Encodable tier ([#275](https://github.com/ROKT/rokt-ux-helper-ios/pull/275))
- Add PR app size impact report ([#296](https://github.com/ROKT/rokt-ux-helper-ios/pull/296))
- Resolve nested image fields in catalog placeholders ([#294](https://github.com/ROKT/rokt-ux-helper-ios/pull/294))
- Support image scale styles ([#293](https://github.com/ROKT/rokt-ux-helper-ios/pull/293))

### Fixed

- Re-sync RichText colour to live colour scheme on appear ([#295](https://github.com/ROKT/rokt-ux-helper-ios/pull/295))
- Ignore invalid alt text for images ([#290](https://github.com/ROKT/rokt-ux-helper-ios/pull/290))

### Changed

- Bump actions/checkout from 6.0.2 to 6.0.3 ([#297](https://github.com/ROKT/rokt-ux-helper-ios/pull/297))
- Upgrade trunk ([#292](https://github.com/ROKT/rokt-ux-helper-ios/pull/292))
- Add public-repo confidentiality guidance ([#291](https://github.com/ROKT/rokt-ux-helper-ios/pull/291))
- Add AGENTS.md and clarify CHANGELOG is auto-generated ([#287](https://github.com/ROKT/rokt-ux-helper-ios/pull/287))

## [0.10.12] - 2026-05-21

### Fixed

- Scale inter-block spacer by lineHeight ratio ([#288](https://github.com/ROKT/rokt-ux-helper-ios/pull/288))

## [0.10.11] - 2026-05-20

### Added

- Support `<ul>`, `<ol>`, `<li>` in HTML parser ([#285](https://github.com/ROKT/rokt-ux-helper-ios/pull/285))
- Support `<p>` tag in HTML parser ([#284](https://github.com/ROKT/rokt-ux-helper-ios/pull/284))

## [0.10.10] - 2026-05-19

### Fixed

- Prevent duplicate taps while payment is in flight ([#280](https://github.com/ROKT/rokt-ux-helper-ios/pull/280))
- Avoid stale presenters for overlay layouts ([#279](https://github.com/ROKT/rokt-ux-helper-ios/pull/279))

### Changed

- Bump trunk-io/trunk-action from 1.2.4 to 1.3.1 ([#281](https://github.com/ROKT/rokt-ux-helper-ios/pull/281))
- Bump actions/create-github-app-token from 3.1.1 to 3.2.0 ([#282](https://github.com/ROKT/rokt-ux-helper-ios/pull/282))

## [0.10.9] - 2026-05-14

### Added

- Multi-detent bottom sheet driven by ExpandedState ([#277](https://github.com/ROKT/rokt-ux-helper-ios/pull/277))

## [0.10.8] - 2026-05-12

### Fixed

- Improve image carousel swiping in sheets ([#273](https://github.com/ROKT/rokt-ux-helper-ios/pull/273))

### Changed

- Upgrade trunk to 1.25.0 ([#270](https://github.com/ROKT/rokt-ux-helper-ios/pull/270))

## [0.10.7] - 2026-05-01

### Fixed

- Sync layoutSchemaVersion with dcui-swift-schema and guard drift ([#269](https://github.com/ROKT/rokt-ux-helper-ios/pull/269))

## [0.10.6] - 2026-04-30

### Added

- Bump dcui-swift-schema to 2.7.0 for Card payment provider ([#267](https://github.com/ROKT/rokt-ux-helper-ios/pull/267))

## [0.10.5] - 2026-04-28

### Added

- Add PayPal payment confirmation flow with runtime catalog data ([#265](https://github.com/ROKT/rokt-ux-helper-ios/pull/265))

## [0.10.4] - 2026-04-24

### Removed

- `SignalCartItemForwardPaymentInitiated`, `SignalCartItemForwardPaymentSuccess`, and `SignalCartItemForwardPaymentFailure` cases from `RoktUXEventType` (rejected by `/v2/events` — never existed in Kafka) ([#263](https://github.com/ROKT/rokt-ux-helper-ios/pull/263))

### Fixed

- Align forward-payment events with backend-accepted types ([#263](https://github.com/ROKT/rokt-ux-helper-ios/pull/263))

### Changed

- Forward-payment flow now emits `SignalCartItemInstantPurchaseInitiated` on tap; success/failure signals are no longer emitted client-side (backend emits them) ([#263](https://github.com/ROKT/rokt-ux-helper-ios/pull/263))

## [0.10.3] - 2026-04-24

### Fixed

- Send sale price (not original price) in cart item events ([#261](https://github.com/ROKT/rokt-ux-helper-ios/pull/261))

## [0.10.2] - 2026-04-23

### Added

- Expose TransactionData on CartItemForwardPayment event (UTYP-1406) ([#259](https://github.com/ROKT/rokt-ux-helper-ios/pull/259))

## [0.10.1] - 2026-04-21

### Fixed

- Make RoktIntegrationInfoDetails properties public ([#257](https://github.com/ROKT/rokt-ux-helper-ios/pull/257))

## [0.10.0] - 2026-04-20

### Added

- Expose TransactionData on CartItemDevicePay event ([#255](https://github.com/ROKT/rokt-ux-helper-ios/pull/255))
- Add AFTERPAY case to supported payment methods enum ([#254](https://github.com/ROKT/rokt-ux-helper-ios/pull/254))
- Add afterpay and child node support in CatalogDevicePayButtonComponent ([#249](https://github.com/ROKT/rokt-ux-helper-ios/pull/249))
- Add releasing guidelines to RELEASING.md ([#252](https://github.com/ROKT/rokt-ux-helper-ios/pull/252))
- Add forward-payment flow for CatalogResponseButton (UTYP-1394) ([#248](https://github.com/ROKT/rokt-ux-helper-ios/pull/248))
- Decode transactionData on Offer for PPU on iOS (UTYP-1396) ([#251](https://github.com/ROKT/rokt-ux-helper-ios/pull/251))

### Fixed

- Hide dropdown when no choice exists ([#250](https://github.com/ROKT/rokt-ux-helper-ios/pull/250))
- Harden GitHub Actions workflows and add zizmor CI check ([#245](https://github.com/ROKT/rokt-ux-helper-ios/pull/245))

### Changed

- Bump actions/create-github-app-token from 3.0.0 to 3.1.1 ([#247](https://github.com/ROKT/rokt-ux-helper-ios/pull/247))
- Bump peter-evans/create-pull-request from 8.1.0 to 8.1.1 ([#246](https://github.com/ROKT/rokt-ux-helper-ios/pull/246))
- Bump github.com/pointfreeco/swift-snapshot-testing from 1.19.1 to 1.19.2 ([#244](https://github.com/ROKT/rokt-ux-helper-ios/pull/244))

## [0.9.1] - 2026-04-03

### Added

- Hardcode paymentResult custom state key in CatalogDevicePayButtonViewModel ([#242](https://github.com/ROKT/rokt-ux-helper-ios/pull/242))

## [0.9.0] - 2026-04-02

### Added

- Shoppable ads ([#239](https://github.com/ROKT/rokt-ux-helper-ios/pull/239))
- Add global custom state, form validation, and placeholder predicate infrastructure ([#227](https://github.com/ROKT/rokt-ux-helper-ios/pull/227))

### Fixed

- Pin GitHub Actions to commit SHAs for supply chain security ([#229](https://github.com/ROKT/rokt-ux-helper-ios/pull/229))

### Changed

- Remove note from readme ([#230](https://github.com/ROKT/rokt-ux-helper-ios/pull/230))

## [0.8.3] - 2026-03-30

### Added

- Add device pay, user interaction, and instant purchase dismissal events ([#226](https://github.com/ROKT/rokt-ux-helper-ios/pull/226))

### Fixed

- Replace WebKit HTML parsing with lightweight custom parser ([#219](https://github.com/ROKT/rokt-ux-helper-ios/pull/219))
- Always parse HTML in RichText when defaultStyle is nil ([#220](https://github.com/ROKT/rokt-ux-helper-ios/pull/220))

### Changed

- Remove license compliance comment lines from file headers ([#225](https://github.com/ROKT/rokt-ux-helper-ios/pull/225))
- Add schema-agnostic data foundation for shoppable ads ([#223](https://github.com/ROKT/rokt-ux-helper-ios/pull/223))
- Expand and document snapshot testing ([#222](https://github.com/ROKT/rokt-ux-helper-ios/pull/222))
- Adopt shared Rokt changelog generation action ([#224](https://github.com/ROKT/rokt-ux-helper-ios/pull/224))
- Add snapshot testing section to README ([#221](https://github.com/ROKT/rokt-ux-helper-ios/pull/221))

## [0.8.2] - 2026-03-23

### Added

- Add CocoaPods distribution support with `RoktUXHelper.podspec`

### Fixed

- Fix iOS deployment target in `Package.swift` from iOS 12 to iOS 15 to match actual requirement
- Fix redundant protocol conformance declarations that caused CocoaPods build failures

## [0.8.1] - 2026-02-23

### Fixed

- Fix `SignalViewed` visibility timer check so offers emit viewed events at 50%+ visibility without requiring interaction.

## [0.8.0] - 2026-02-05

### Added

- Add configurable log levels via `RoktUX.setLogLevel(_:)` and `RoktUXConfig.Builder.logLevel(_:)`

### Deprecated

- Deprecate `RoktUXConfig.Builder.enableLogging(_:)` in favor of `logLevel(_:)`

### Fixed

- Fix crash when HTML to AttributedString conversion occurs on background thread
- Fix potential crashes from Combine subscriptions not being properly cancelled in ViewModels
- Fix crashes caused by SwiftUI state updates occurring on background threads

## [0.7.6] - 2026-01-26

### Fixed

- Fix inverted DataImageCarousel indicator colors (seen vs not-seen styles)
- Fix ImageCarouselIndicator item inheriting background color from container instead of using transparent background

## [0.7.5] - 2025-12-10

### Fixed

- Fix ScrollableColumn and ScrollableRow ignoring dimension maxHeight/maxWidth constraints when weight is set

## [0.7.4] - 2025-10-24

### Added

- Add support of new animation style for DataImageCarousel
- Add support of new style for ImageCarouselIndicator

### Fixed

- Fix visualization ImageCarouselIndicator
- Fix ProgressIndicator behavior when the page changes inside CarouselDistribution

## [0.7.3] - 2025-09-18

## [0.7.2] - 2025-09-17

### Fixed

- Fixed thread safety crash in DistributionComponents when transitioning between offers

## [0.7.1] - 2025-08-22

### Fixed

- Handle negative values in `Progression` predicate of `When` component

## [0.7.0] - 2025-08-19

### Added

- Hide the Creative Response Component when the actionType is external

### Fixed

- SignalViewed reporting for offers

### Changed

- `CarouselDistribution` styling behavior and dynamic page height

## [0.6.0] - 2025-08-05

### Added

- Add support to all distributions for clickable progress
- Fallback `imageKey` support in `DataImage` and `DataImageCarousel` nodes

### Fixed

- Ignore sub-pixel height changes by rounding before size-change callback

## [0.5.1] - 2025-06-18

### Added

- Added voiceover accessibility button trait to CloseButtonComponent, CatalogResponseButtonComponent, CreativeResponseComponent, ProgressControlComponent, & ToggleButtonComponent
- Added voiceover accessibility link trait to StaticLinkComponent

## [0.5.0] - 2025-05-28

### Added

- Enhanced offer viewed signals

## [0.4.0] - 2025-04-03

### Added

- DataImageCarousel node supported
- CatalogStackedCollection and CatalogResponseButton node supported
- `Passthrough` support in `LinkOpenTarget`

### Changed

- Refactored BNF mapping logic to simplify logic

## [0.3.1] - 2025-02-27

### Fixed

- limit view dimensions to 2 decimal places to resolve precision issues.

## [0.3.0] - 2025-02-06

### Changed

- Refactored all public classes to include the RoktUX prefix for consistency.
- Optimized rendering performance for complex layouts.

### Fixed

- Image handling: If an image fails to download, the ImageView and its styles will be removed.
- Dark Mode configuration changes now correctly apply to all offers.

## [0.2.0] - 2024-12-17

### Added

- Debug log supported
- Cache functionality for viewState Added

### Changed

- Replaced _attribute_ with _eventData_ in the RoktEventRequest

### Fixed

- Fixed fetching image twice

## [0.1.0] - 2024-10-30

### Added

- Initial implementation of UX Helper

[unreleased]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.3.0...HEAD
[2.3.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.2.1...2.3.0
[2.2.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.2.0...2.2.1
[2.2.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.1.6...2.2.0
[2.1.6]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.1.5...2.1.6
[2.1.5]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.1.4...2.1.5
[2.1.4]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.1.3...2.1.4
[2.1.3]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.1.2...2.1.3
[2.1.2]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.1.1...2.1.2
[2.1.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.1.0...2.1.1
[2.1.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/2.0.0...2.1.0
[2.0.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/1.0.1...2.0.0
[1.0.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/1.0.0...1.0.1
[1.0.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.13.0...1.0.0
[0.13.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.12.3...0.13.0
[0.12.3]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.12.2...0.12.3
[0.12.2]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.12.1...0.12.2
[0.12.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.12.0...0.12.1
[0.12.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.11.0...0.12.0
[0.11.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.12...0.11.0
[0.10.12]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.11...0.10.12
[0.10.11]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.10...0.10.11
[0.10.10]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.9...0.10.10
[0.10.9]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.8...0.10.9
[0.10.8]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.7...0.10.8
[0.10.7]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.6...0.10.7
[0.10.6]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.5...0.10.6
[0.10.5]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.4...0.10.5
[0.10.4]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.3...0.10.4
[0.10.3]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.2...0.10.3
[0.10.2]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.1...0.10.2
[0.10.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.10.0...0.10.1
[0.10.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.9.1...0.10.0
[0.9.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.9.0...0.9.1
[0.9.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.8.3...0.9.0
[0.8.3]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.8.2...0.8.3
[0.8.2]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.8.1...0.8.2
[0.8.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.8.0...0.8.1
[0.8.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.7.6...0.8.0
[0.7.6]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.7.5...0.7.6
[0.7.5]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.7.4...0.7.5
[0.7.4]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.7.3...0.7.4
[0.7.3]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.7.2...0.7.3
[0.7.2]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.7.1...0.7.2
[0.7.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.7.0...0.7.1
[0.7.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.6.0...0.7.0
[0.6.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.5.1...0.6.0
[0.5.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/0.5.0...0.5.1
[0.5.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/v0.4.0...0.5.0
[0.4.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/ROKT/rokt-ux-helper-ios/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/ROKT/rokt-ux-helper-ios/compare/...v0.1.0
