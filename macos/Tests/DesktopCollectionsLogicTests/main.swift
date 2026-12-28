import Foundation

// Whatever a test touches, it must never be the real settings of the person running it.
let testFolder = FileManager.default.temporaryDirectory
    .appendingPathComponent("desktop-collections-tests-\(UUID().uuidString)", isDirectory: true)
AppPaths.overrideDirectory = testFolder
DesktopShortcuts.store = TestShortcuts()
atexit { try? FileManager.default.removeItem(at: testFolder) }

do {
    var suite = TestSuite()
    try suite.run("spaces public diagnostics remain available", testSpacesPublicDiagnosticsRemainAvailableWithoutPrivateSymbols)
    try suite.run("spaces private reads require symbols", testSpacesPrivateReadsAreDisabledWhenSymbolsAreMissing)
    try suite.run("spaces movement is marked as known issue", testSpacesWindowMovementIsMarkedAsKnownIssue)
    try suite.run("spaces Mission Control and Launchpad availability", testSpacesMissionControlAndLaunchpadAvailability)
    try suite.run("debug log is private and limited", testDebugLogIsPrivateAndLimited)
    try suite.run("invalid settings are preserved", testInvalidSettingsArePreserved)
    try suite.run(
        "oversized settings recovery is lossless and writes stay bounded",
        testOversizedSettingsRecoveryIsLosslessAndWritesStayBounded
    )
    try suite.run(
        "settings store scheduled save coalesces and clears load error",
        testSettingsStoreScheduledSaveCoalescesAndClearsLoadError
    )
    try suite.run("default desktop assignments", testDefaultDesktopAssignments)
    try suite.run("desktop shortcuts are those of macOS", testDesktopShortcutsAreThoseOfMacOS)
    try suite.run("displays switch together if their keys fit", testDisplaysSwitchTogetherIfTheirKeysFit)
    try suite.run("the app turns on only what is off", testTheAppTurnsOnOnlyWhatIsOff)
    try suite.run("desktop shortcuts need one answer", testDesktopShortcutsNeedOneAnswer)
    try suite.run("the settings show what is missing", testTheSettingsShowWhatIsMissing)
    try suite.run("the guide stays at the system settings", testTheGuideStaysAtTheSystemSettings)
    try suite.run("direct collection shortcut numbers", testDirectCollectionShortcutNumbers)
    try suite.run("shortcut monitor with a busy main thread", testShortcutMonitorDoesNotWaitForABusyMainThread)
    try suite.run("looking at a collection does not switch to it", testLookingAtACollectionDoesNotSwitchToIt)
    try suite.run("collections change their order", testCollectionsChangeTheirOrder)
    try suite.run("bubbles are arranged like on Linux", testBubblesAreArrangedLikeOnLinux)
    try suite.run("bubbles make room like on Linux", testBubblesMakeRoomLikeOnLinux)
    try suite.run("keys do the same with bubbles as on Linux", testKeysDoTheSameAsOnLinux)
    try suite.run("chosen places never change by themselves", testChosenPlacesNeverChangeByThemselves)
    try suite.run("bubbles stay where they are", testBubblesStayWhereTheyAre)
    try suite.run("drops follow the shared rules", testDropsFollowTheSharedRules)
    try suite.run("bubbles move smoothly", testBubblesMoveSmoothly)
    try suite.run("bubbles move like on Linux", testBubblesMoveLikeOnLinux)
    try suite.run("carried bubbles stay where they are dropped", testCarriedBubblesStayWhereTheyAreDropped)
    try suite.run("thrown bubbles go on a bit", testThrownBubblesGoOnABit)
    try suite.run("swapped bubbles come to rest", testSwappedBubblesComeToRest)
    try suite.run("bubbles only move for a reason", testBubblesOnlyMoveForAReason)
    try suite.run("a cancelled drag puts everything back", testACancelledDragPutsEverythingBack)
    try suite.run("a bubble feels the app that it gets", testABubbleFeelsTheAppThatItGets)
    try suite.run("nothing stays behind after a quick drag", testNothingStaysBehindAfterAQuickDrag)
    try suite.run("branches of a bubble stay until they are gone", testBranchesStayUntilTheyAreGone)
    try suite.run("clouds go around their discs", testCloudsGoAroundTheirDiscs)
    try suite.run("dragging apps between bubbles", testDraggingAppsBetweenBubbles)
    try suite.run("hidden apps stay aside", testHiddenAppsStayAside)
    try suite.run("undo while the options of an app are open", testUndoWhileTheOptionsOfAnAppAreOpen)
    try suite.run("another page starts fresh", testAnotherPageStartsFresh)
    try suite.run("a drag without an end", testADragWithoutAnEnd)
    try suite.run("clicks on bubbles", testClicksOnBubbles)
    try suite.run("bubbles stay where somebody puts them", testBubblesStayWhereSomebodyPutsThem)
    try suite.run("the first drag can be taken back", testTheFirstDragCanBeTakenBack)
    try suite.run("unsorted apps have a place as well", testUnsortedAppsHaveAPlaceAsWell)
    try suite.run("bubbles move without a pointer", testBubblesMoveWithoutAPointer)
    try suite.run("places of bubbles are saved", testPlacesOfBubblesAreSaved)
    try suite.run("apps come from the Finder", testAppsComeFromTheFinder)
    try suite.run("new collections take a dropped app", testNewCollectionsTakeADroppedApp)
    try suite.run("bubbles with the keyboard", testBubblesWithTheKeyboard)
    try suite.run("bubbles tell VoiceOver what they show", testBubblesTellVoiceOverWhatTheyShow)
    try suite.run("tooltips tell the whole name", testTooltipsTellTheWholeName)
    try suite.run("hints say what a drop does", testHintsSayWhatADropDoes)
    try suite.run("every desktop starts as a collection", testEveryDesktopStartsAsACollection)
    try suite.run("collections follow their desktops", testCollectionsFollowTheirDesktops)
    try suite.run("numbers of another arrangement move together", testNumbersOfAnotherArrangementMoveTogether)
    try suite.run("a new collection asks for its desktop", testANewCollectionAsksForItsDesktop)
    try suite.run("a removed collection takes only its own desktops", testARemovedCollectionTakesOnlyItsOwnDesktops)
    try suite.run("matching desktops to collections", testMatchingDesktopsToCollections)
    try suite.run("Cancel never deletes anything", testCancelNeverDeletesAnything)
    try suite.run("questions name their losses", testQuestionsNameTheirLosses)
    try suite.run("highlight follows the pointer from row to row", testHighlightFollowsThePointerFromRowToRow)
    try suite.run("nothing reacts while a page scrolls", testNothingReactsWhileAPageScrolls)
    try suite.run("movements pass the shared cases", testMovementsPassTheSharedCases)
    try suite.run("nothing jumps or swings", testNothingJumpsOrSwings)
    try suite.run("sliders tune the animations", testSlidersTuneTheAnimations)
    try suite.run("tuned animations are saved", testTunedAnimationsAreSaved)
    try suite.run("the sliders stay on the display", testTheSlidersStayOnTheDisplay)
    try suite.run("keys fill the drawn keyboard", testKeysFillTheDrawnKeyboard)
    try suite.run("keys and shortcuts show each other", testKeysAndShortcutsShowEachOther)
    try suite.run("held keys show what they do", testHeldKeysShowWhatTheyDo)
    try suite.run("activity charts pass the shared cases", testActivityChartsPassTheSharedCases)
    try suite.run("activity journal reads the shared lines", testActivityJournalReadsTheSharedLines)
    try suite.run("activity journal keeps a year and forgets apps", testActivityJournalKeepsAYearAndForgetsApps)
    try suite.run("a slow start counts where it was chosen", testASlowStartCountsWhereItWasChosen)
    try suite.run("activity ring keeps collections together", testActivityRingKeepsCollectionsTogether)
    try suite.run("activity page starts with what it knows", testActivityPageStartsWithWhatItKnows)
    try suite.run("activity words say what is shown", testActivityWordsSayWhatIsShown)
    try suite.run("desktops change one after the other", testDesktopsChangeOneAfterTheOther)
    try suite.run("apps without a collection", testAppsWithoutACollection)
    try suite.run("browsers and Finder have own windows", testBrowsersAndFinderHaveOwnWindows)
    try suite.run("own window choices leave no trace", testOwnWindowChoicesLeaveNoTrace)
    try suite.run("menu bar apps count if they are in a collection", testMenuBarAppsCountIfTheyAreInACollection)
    try suite.run("nobody watches an app that is gone", testNobodyWatchesAnAppThatIsGone)
    try suite.run("the real apps stay out of tests", testTheRealAppsStayOutOfTests)
    try suite.run("a process tells how it was started", testAProcessTellsHowItWasStarted)
    try suite.run("a browser that a tool runs without a window is no open app", testABrowserThatAToolRunsWithoutAWindowIsNoOpenApp)
    try suite.run("of two open browsers the one with the usual data is meant", testOfTwoOpenBrowsersTheOneWithTheUsualDataIsMeant)
    try suite.run("apps that start hidden are asked for their window", testAppsThatStartHiddenAreAskedForTheirWindowOnce)
    try suite.run("unfinished edits survive newer settings", testUnfinishedEditsSurviveNewerSettings)
    try suite.run("display arrangement looks like the desk", testDisplayArrangementLooksLikeTheDesk)
    try suite.run("every settings page can be shown", testEverySettingsPageCanBeShown)
    try suite.run("keyboard reaches the fields of the pages", testKeyboardReachesTheFieldsOfThePages)
    try suite.run("a hidden app is in no other place", testAHiddenAppIsInNoOtherPlace)
    try suite.run("switcher preview leaves no trace", testSwitcherPreviewLeavesNoTrace)
    try suite.run("pictures end as they begin", testPicturesEndAsTheyBegin)
    try suite.run("shortcut recorder", testShortcutRecorder)
    try suite.run("shortcuts look like keys", testShortcutsLookLikeKeys)
    try suite.run(
        "settings shortcut conflicts use physical keys",
        testSettingsShortcutConflictsUsePhysicalKeysAndReserveCollectionChords
    )
    try suite.run(
        "settings shortcut reset, conflict identification, and named keys",
        testSettingsShortcutResetConflictIdentificationAndNamedKeys
    )
    try suite.run("native Desktop Space map uses actual user counts", testNativeDesktopSpaceMapUsesActualUserSpaceCounts)
    try suite.run("native Desktop Space map rejects incomplete targets", testNativeDesktopSpaceMapRejectsIncompleteTargets)
    try suite.run("native Desktop Space map rejects non-bijective displays", testNativeDesktopSpaceMapRejectsNonBijectiveDisplays)
    try suite.run("settings defaults are backfilled", testSettingsDefaultsAreBackfilled)
    try suite.run("impossible desktop numbers count as missing", testImpossibleDesktopNumbersCountAsMissing)
    try suite.run("loaded shortcut conflicts are disabled", testLoadedShortcutConflictsAreDisabledDeterministically)
    try suite.run("onboarding consent policy", testOnboardingConsentPolicy)
    try suite.run("settings navigation groups", testSettingsNavigationGroupsCoverEveryTabOnce)
    try suite.run("new users start with some apps", testNewUsersStartWithSomeApps)
    try suite.run("settings reset levels", testSettingsResetLevelsPreserveTheExpectedData)
    try suite.run("settings service collection mutations", testSettingsServiceCollectionMutations)
    try suite.run("workspace naming settings and labels", testWorkspaceNamingSettingsAndLabels)
    try suite.run("switcher app display name settings", testSwitcherAppDisplayNameSettings)
    try suite.run("settings service shortcut conflicts", testSettingsServiceShortcutConflicts)
    try suite.run("settings quick access and collection assignments coexist", testSettingsQuickAccessAndCollectionAssignmentsCoexist)
    try suite.run("settings forget switcher application", testSettingsForgetSwitcherApplicationRemovesEveryReference)
    try suite.run("settings service browser preference", testSettingsServiceBrowserPreference)
    try suite.run("link routing uses assigned browser when preferred family is unavailable", testLinkRoutingUsesAssignedBrowserWhenPreferredFamilyIsUnassigned)
    try suite.run("link routing prefers assigned family variant", testLinkRoutingPrefersAssignedFamilyVariant)
    try suite.run("link routing fallback is deterministic", testLinkRoutingFallbackIsDeterministic)
    try suite.run("link routing can require preferred browser family", testLinkRoutingCanRequirePreferredBrowserFamily)
    try suite.run("routed application paths verify bundle identity", testRoutedApplicationPathPolicyVerifiesBundleIdentity)
    try suite.run("remembered apps notice every replacement", testRememberedAppsNoticeEveryReplacement)
    try suite.run("browser family classification", testBrowserFamilyClassification)
    try suite.run("browser classifier rejects Chrome web apps", testBrowserApplicationClassifierRejectsChromeWebApps)
    try suite.run("browser classifier accepts full and Parall browsers", testBrowserApplicationClassifierAcceptsFullAndParallBrowsers)
    try suite.run("link types change only what is missing", testLinkTypesChangeOnlyWhatIsMissing)
    try suite.run("editor links come here and go back", testEditorLinksComeHereAndGoBack)
    try suite.run("editor links of an older version go back", testEditorLinksOfAnOlderVersionGoBack)
    try suite.run("editor links find their editor", testEditorLinksFindTheirEditor)
    try suite.run("copies of an app are told apart", testCopiesOfAnAppAreToldApart)
    try suite.run("a link to an app is the same app", testALinkToAnAppIsTheSameApp)
    try suite.run("link routing serializes handler changes", testURLHandlerChangeStateSerializesUpdates)
    try suite.run("incoming link kinds", testIncomingLinkKinds)
    try suite.run("links belong to the visible collection", testLinksBelongToTheVisibleCollection)
    try suite.run("another collection on the screen is noticed", testAnotherCollectionOnTheScreenIsNoticed)
    try suite.run("links stay out of other collections", testLinksStayOutOfOtherCollections)
    try suite.run("Desktop Collections app links parse safely", testDesktopCollectionsAppLinksParseSafely)
    try suite.run("Desktop Collections app links reject invalid targets", testDesktopCollectionsAppLinksRejectInvalidTargets)
    try suite.run("generic app link payload sanitization", testGenericAppLinkPayloadSanitization)
    try suite.run("VS Code link sanitization", testVSCodeLinkSanitization)
    try suite.run("VS Code fork URL routing", testCodeEditorURLSchemeRouting)
    try suite.run("VS Code routing candidate priority", testCodeEditorRoutingCandidatePriority)
    try suite.run(
        "incoming link security hardening and editor schemes",
        testIncomingLinkSecurityHardeningAndEditorSchemes
    )
    try suite.run("collection window actions", testCollectionWindowActions)
    try suite.run("collection window shortcuts", testCollectionWindowShortcuts)
    try suite.run("links start the right copy of an app", testLinksStartTheRightCopyOfAnApp)
    try suite.run("link delivery plan awaits mid-launch and delivers directly to zero-window browsers", testLinkDeliveryPlanLaunchingAndZeroWindowRunningProcesses)
    try suite.run("link delivery plan selects visible, collection, or new collection windows", testLinkDeliveryPlanCollectionWindowSelectionAndCreation)
    try suite.run("AppleEvent delivery status classification and retry backoff", testAppleEventStatusClassificationAndRetryBackoff)
    try suite.run("new window detection handles collection, visible mismatch, and fullscreen grace", testNewWindowSelectionHandlesCollectionVisibleAndFullscreenGrace)
    try suite.run("AX menu bar New Window matching works across apps and locales", testApplicationMenuCommandPolicyMatchesNewWindowAcrossLocalesAndApps)
    try suite.run("New windows are found in the profile menu of Safari", testNewWindowIsFoundInTheProfileMenuOfSafari)
    try suite.run("initial blank tab cleanup decisions preserve user tabs and close empty tabs", testInitialBlankTabCleanupDecisions)
    try suite.run("initial blank tab close button and menu item matching", testInitialBlankTabCloseButtonAndMenuMatching)
    try suite.run(
        "fullscreen tracker maps end-appended Space to live origin",
        testFullscreenTrackerMapsEndAppendedSpaceToLiveOrigin
    )
    try suite.run(
        "fullscreen tracker live origin beats stale window history and survives revisit",
        testFullscreenTrackerLiveOriginBeatsStaleWindowHistoryAndSurvivesRevisit
    )
    try suite.run(
        "fullscreen tracker pre-existing Space uses display order without rebinding",
        testFullscreenTrackerPreexistingSpaceUsesDisplayOrderAndIsNotOverwritten
    )
    try suite.run(
        "fullscreen window stays in collection row via known windows and everywhere planner",
        testFullscreenWindowStaysInCollectionRowViaKnownWindowsAndEverywherePlanner
    )
    try suite.run(
        "collection window policy respects active fullscreen Space when reusing",
        testCollectionWindowPolicyRespectsActiveFullscreenSpaceWhenReusing
    )
    try suite.run(
        "fullscreen app switching targets fullscreen Space instead of collection desktop",
        testFullscreenSwitchTargetsFullscreenSpaceInsteadOfCollectionDesktop
    )
    try suite.run("switcher transition repairs only mismatched displays", testSwitcherTransitionRepairsOnlyMismatchedDisplays)
    try suite.run("switcher transition repairs displays with missing maps", testSwitcherTransitionRepairsDisplaysWithMissingMaps)
    try suite.run("switcher transition preserves selected window display", testSwitcherTransitionPreservesSelectedWindowDisplay)
    try suite.run("switcher transition uses activation display fallback", testSwitcherTransitionUsesActivationChangeAsDisplayFallback)
    try suite.run("switcher transition consumes unexpected movement budget", testSwitcherTransitionConsumesUnexpectedMovementBudget)
    try suite.run("switcher transition uses only focused app window display", testSwitcherTransitionUsesOnlyFocusedAppWindowDisplay)
    try suite.run("switcher transition preserves ambiguous window displays", testSwitcherTransitionPreservesAmbiguousWindowDisplays)
    try suite.run(
        "switcher transition uses collection-first order for everywhere and All Desktops apps",
        testSwitcherTransitionOrderUsesCollectionFirstForEverywhereAndAllDesktops
    )
    try suite.run(
        "switcher transition collection-first plan switches every mismatched display",
        testSwitcherTransitionCollectionFirstSwitchesEveryMismatchedDisplay
    )
    try suite.run(
        "switcher transition switches display when focused window spans target Space",
        testSwitcherTransitionSwitchesDisplayWhenFocusedWindowIsAlsoOnExpectedSpace
    )
    try suite.run("switcher row hidden mode", testSwitcherRowsHiddenMode)
    try suite.run("switcher hidden mode keeps everywhere search items", testSwitcherHiddenModeKeepsEverywhereSearchItems)
    try suite.run("switcher search-only apps stay out of normal rows", testSwitcherSearchOnlyAppsStayOutOfNormalRows)
    try suite.run("switcher search includes everywhere apps", testSwitcherSearchIncludesEverywhereApps)
    try suite.run("switcher search includes search-only apps for typed queries", testSwitcherSearchIncludesSearchOnlyAppsOnlyForTypedQueries)
    try suite.run("switcher search prefers explicit collection copy", testSwitcherSearchPrefersExplicitCollectionCopyOverSearchOnlyCopy)
    try suite.run("switcher search-only accent follows open window collection", testSwitcherSearchOnlyAccentUsesOpenWindowCollection)
    try suite.run("switcher search-only accent requires an open window", testSwitcherSearchOnlyAccentRequiresAnOpenWindow)
    try suite.run("switcher search-only target uses remote collection", testSwitcherSearchOnlyTargetUsesRemoteOpenWindowCollection)
    try suite.run("switcher search-only target stays local", testSwitcherSearchOnlyTargetStaysLocalWhenWindowIsPresent)
    try suite.run("switcher search-only open windows join their collection", testSwitcherSearchOnlyOpenWindowsJoinOwningCollection)
    try suite.run("switcher search-only windowless apps remain hidden", testSwitcherSearchOnlyWindowlessAppsRemainSearchOnly)
    try suite.run("switcher search accepts letters while Option is held", testSwitcherSearchAcceptsLettersWhileOptionIsHeld)
    try suite.run("the switcher stays open while desktops follow", testTheSwitcherStaysOpenWhileDesktopsFollow)
    try suite.run("the switcher closes when another app gets the focus", testTheSwitcherClosesWhenAnotherAppGetsTheFocus)
    try suite.run("the switcher takes keys but none for the desktops", testTheSwitcherTakesKeysButNoneForTheDesktops)
    try suite.run("switcher search ranks prefixes", testSwitcherSearchRanksPrefixesAndDeduplicates)
    try suite.run("switcher search across collections prefers current copy", testSwitcherSearchAcrossCollectionsPrefersCurrentCopy)
    try suite.run("switcher icon clicks ignore stale indices", testSwitcherIconClickResolutionIgnoresStaleIndices)
    try suite.run("switcher icon clicks abort missing identities", testSwitcherIconClickResolutionAbortsWhenIdentityDisappears)
    try suite.run("switcher icon clicks preserve remote targets", testSwitcherIconClickResolutionPreservesRemoteSearchTarget)
    try suite.run(
        "switcher launch targets recognize extensionless applications",
        testSwitcherLaunchTargetPolicyRecognizesExtensionlessApplicationBundles
    )
    try suite.run(
        "switcher launch targets prefer registered applications",
        testSwitcherLaunchTargetPolicyPrefersRegisteredApplicationForRuntimeBundles
    )
    try suite.run(
        "switcher launch targets reject non-application directories",
        testSwitcherLaunchTargetPolicyRejectsNonApplicationDirectories
    )
    try suite.run("switcher icon source prefers resolved bundle", testSwitcherIconSourcePrefersResolvedBundle)
    try suite.run("switcher row merged mode", testSwitcherRowsMergedMode)
    try suite.run("switcher row top mode", testSwitcherRowsTopMode)
    try suite.run("switcher quick access and collection rows coexist", testSwitcherQuickAccessAndCollectionRowsCoexist)
    try suite.run("switcher row blocklist filtering", testSwitcherRowsBlocklistFiltering)
    try suite.run("switcher row alias assignment", testSwitcherRowsAliasAssignment)
    try suite.run("switcher row stale runtime resolves", testSwitcherRowsStaleRuntimeAssignmentResolvesByStableAlias)
    try suite.run("switcher row ambiguous stale runtime stays unassigned", testSwitcherRowsAmbiguousStaleRuntimeAssignmentStaysUnassigned)
    try suite.run("switcher row variant assignment avoids shared target alias", testSwitcherRowsVariantAssignmentDoesNotMatchSharedTargetAlias)
    try suite.run("switcher identity matcher rejects ambiguous Parall aliases", testSwitcherIdentityMatcherRejectsAmbiguousParallAliases)
    try suite.run("switcher identity query keeps bundle paths exact", testSwitcherIdentityQueryKeepsBundlePathsExact)
    try suite.run("switcher identity query allows alias reuse", testSwitcherIdentityQueryAllowsAliasBasedReuse)
    try suite.run("switcher rows keep Chrome shortcut variants distinct", testSwitcherRowsKeepChromeShortcutVariantsDistinct)
    try suite.run("switcher row multi collection assignment", testSwitcherRowsMultiCollectionAssignment)
    try suite.run("switcher model resolves each stored identity once", testSwitcherModelResolvesEachStoredIdentityOnce)
    try suite.run("switcher rows add unexpectedly present apps", testSwitcherRowsAddUnexpectedlyPresentApps)
    try suite.run("apps without a place are a row before the first collection", testAppsWithoutAPlaceAreARowBeforeTheFirstCollection)
    try suite.run("their row is only next to the first and the last collection", testAppsWithoutAPlaceAreOnlyNextToTheFirstAndTheLastCollection)
    try suite.run("an app without a place is a guest where its window is", testAnAppWithoutAPlaceIsAGuestWhereItsWindowIs)
    try suite.run("a search finds apps without a place", testASearchFindsAppsWithoutAPlace)
    try suite.run("an app without a place leads to its window", testAnAppWithoutAPlaceLeadsToItsWindow)
    try suite.run("an app without a place says what choosing it does", testAnAppWithoutAPlaceSaysWhatChoosingItDoes)
    try suite.run("the title of apps without a place leads to the settings", testTheTitleOfAppsWithoutAPlaceLeadsToTheSettings)
    try suite.run("switcher rows do not promote search-only apps", testSwitcherRowsDoNotPromoteSearchOnlyAppsToUnexpectedItems)
    try suite.run("switcher everywhere multi-window apps follow windows", testSwitcherEverywhereMultiWindowAppsFollowWindows)
    try suite.run("switcher merged multi-window apps follow windows", testSwitcherMergedMultiWindowAppsFollowWindows)
    try suite.run("switcher explicit multi-window assignments survive reconciliation", testSwitcherExplicitMultiWindowAssignmentsSurviveReconciliation)
    try suite.run("switcher everywhere shared windows use open accent", testSwitcherEverywhereSharedWindowsUseOpenAccent)
    try suite.run("switcher displayed rows include everywhere", testSwitcherDisplayedRowsIncludeEverywhere)
    try suite.run("switcher displayed rows use everywhere return row", testSwitcherDisplayedRowsUseEverywhereReturnRow)
    try suite.run("switcher layout scales up without wrapping", testSwitcherLayoutScalesUpWithoutWrapping)
    try suite.run("switcher layout supports fixed icon sizes", testSwitcherLayoutCanKeepFixedIconSizes)
    try suite.run("switcher layout shrinks before adding rows", testSwitcherLayoutShrinksBeforeAddingRows)
    try suite.run("switcher layout uses configured fit range", testSwitcherLayoutUsesConfiguredFitRange)
    try suite.run("switcher layout expands tiles for large usage icons", testSwitcherLayoutExpandsTilesForLargeUsageIcons)
    try suite.run("switcher usage sizing stays bounded", testSwitcherUsageSizingStaysBounded)
    try suite.run("switcher usage batch sizing matches scalar policy", testSwitcherUsageBatchSizingMatchesScalarPolicy)
    try suite.run("switcher icon sizing range normalization", testSwitcherIconSizeRangeNormalization)
    try suite.run("both handles of the slider work with the keyboard", testBothHandlesOfTheSliderWorkWithTheKeyboard)
    try suite.run("switcher usage tracking stays bounded", testSwitcherUsageTrackingStaysBounded)
    try suite.run("usage statistics use pseudonymous bounded keys", testUsageStatisticsUsePseudonymousBoundedKeys)
    try suite.run("usage statistics serialize concurrent updates", testUsageStatisticsLedgerSerializesConcurrentUpdates)
    try suite.run("usage statistics throttle and clear deterministically", testUsageStatisticsLedgerThrottlesAndClearsDeterministically)
    try suite.run("usage statistics remove one app deterministically", testUsageStatisticsLedgerRemovesOneAppDeterministically)
    try suite.run("usage statistics handle canonical duplicate keys", testUsageStatisticsLedgerHandlesCanonicalDuplicateKeys)
    try suite.run("switcher desktop text includes names", testSwitcherDesktopTextIncludesDesktopNames)
    try suite.run("switcher modifiers return from everywhere row", testSwitcherModifiersReturnFromEverywhereRow)
    try suite.run("switcher modifiers option returns from everywhere row", testSwitcherModifiersOptionReturnsFromEverywhereRow)
    try suite.run(
        "switcher scroll accumulator accumulates trackpad deltas and remainder",
        testSwitcherScrollAccumulatorTrackpadAccumulatesAndCarriesRemainder
    )
    try suite.run(
        "switcher scroll accumulator handles reversal, momentum, and gesture reset",
        testSwitcherScrollAccumulatorReversalMomentumAndGestureReset
    )
    try suite.run(
        "switcher scroll accumulator steps once per discrete wheel detent",
        testSwitcherScrollAccumulatorDiscreteWheelStepsOncePerDetent
    )
    try suite.run("switcher window visibility unknown is usable", testSwitcherWindowVisibilityUnknownIsUsable)
    try suite.run("switcher window visibility detects normal windows", testSwitcherWindowVisibilityDetectsNormalWindows)
    try suite.run("switcher window info index and identity index", testSwitcherWindowInfoIndexAndIdentityIndex)
    try suite.run("switcher window presence resolution", testSwitcherWindowPresenceResolution)
    try suite.run("fresh window inventory tracks lookup failures", testSwitcherKnownWindowsBuilderTracksLookupFailures)
    try suite.run("placement notes name collections", testPlacementNotesNameCollections)
    try suite.run("placement details name desktops and displays", testPlacementDetailsNameDesktopsAndDisplays)
    try suite.run("tiles say why an app is there", testTilesSayWhyAnAppIsThere)
    try suite.run("search result from another collection names it", testSearchResultFromAnotherCollectionNamesItsCollection)
    try suite.run("switcher tile content stays inside the tile", testSwitcherTileContentStaysInsideTile)
    try suite.run("long notes continue on a second line", testLongNotesContinueOnASecondLine)
    try suite.run("switcher tile shows a note that arrives later", testSwitcherTileShowsNoteThatArrivesLater)
    try suite.run("numbers follow the look of the switcher", testNumbersFollowTheLookOfTheSwitcher)
    try suite.run("switcher tile shows the icon of its app", testSwitcherTileShowsTheIconOfItsApp)
    try suite.run("equal texts are only drawn once", testEqualTextsAreOnlyDrawnOnce)
    try suite.run("texts have the colors and size of the display", testTextsHaveTheColorsAndSizeOfTheDisplay)
    try suite.run("texts mix with the panel like labels", testTextsMixWithThePanelLikeLabels)
    try suite.run("icon size preview is exact", testIconSizePreviewIsAsLargeAsTheSwitcher)
    try suite.run("damaged settings without backup are never replaced", testDamagedSettingsWithoutBackupAreNeverReplaced)
    try suite.run("unknown choices keep the collections", testUnknownChoicesFromNewerVersionsKeepTheCollections)
    try suite.run("collection shortcuts let other keys pass", testCollectionShortcutsLetOtherKeysPass)
    try suite.run("activity days follow the local calendar", testActivityDaysFollowTheLocalCalendar)
    try suite.run("shared link fixtures", testSharedLinkFixtures)
    try suite.run("shared search fixtures", testSharedSearchFixtures)
    try suite.run("shared layout fixtures", testSharedLayoutFixtures)
    try suite.run("rejected parameter names are not repeated", testRejectedParameterNamesAreNotRepeated)
    try suite.run("update feed offers the newest finished macOS release", testUpdateFeedOffersTheNewestFinishedRelease)
    try suite.run("update feed accepts files of this repository only", testUpdateFeedAcceptsFilesOfThisRepositoryOnly)
    try suite.run("update checksum must match", testUpdateChecksumMustMatch)
    try suite.run("updates replace only the same app of the same signer", testUpdatesReplaceOnlyTheSameAppOfTheSameSigner)
    try suite.run("automatic updates are off by default", testAutomaticUpdatesAreOffByDefault)
    suite.finish()
} catch {
    fputs("\(error)\n", stderr)
    exit(1)
}
