Scriptname NewInventoryPlayer extends ReferenceAlias

; Acquisition history groups by BASE FORM. The UI maps to actual current native
; inventory rows for actions, without inventing persistent instance IDs.
Struct Acquisition
    Form Item
    Int Count
    Float At
EndStruct

; Queue changes in event order. A pickup gets its timestamp here, even if
; the menu or timer processes the change later.
Struct InventoryDelta
    Form Item
    Int Count
    Bool Added
    Float At
    ObjectReference ItemRef
    ObjectReference OtherContainer
EndStruct

Acquisition[] History
InventoryDelta[] Pending
; History uses elapsed play time in seconds. LastReal is only a baseline
; for this session, so loading a save does not age items while offline.
Float ActiveSeconds = 0.0
Int WindowMinutes = 60
Float LastReal = 0.0
Bool LastAllowed = False
Bool Initialized = False
Bool Enabled = False
Bool Processing = False
Bool Viewing = False
String ViewingMenu = "PipboyMenu"
Bool Opening = False
Bool Rendering = False
Bool RefreshingView = False
Bool TabMode = True
Int TabSession = 0
Bool NewFirst = True
Int SettingsVersion = 0
Bool ShowItemAge = True
Bool OpenOnNew = False
Bool IncludeBottleCaps = False
Bool QueueLost = False
Int NoReferenceEvents = 0
Int ReferenceEvents = 0
Int LostEvents = 0
Int EvictedBatches = 0
String StatusNote = ""

Event OnAliasInit()
    Setup()
EndEvent

Event OnPlayerLoadGame()
    ; Saved transient ownership must never block a new session after rollback.
    Processing = False
    Viewing = False
    ViewingMenu = "PipboyMenu"
    Opening = False
    Rendering = False
    RefreshingView = False
    If UI.IsMenuOpen("NewInventoryPreview")
        UI.CloseMenu("NewInventoryPreview")
    EndIf
    ; A running, filled player alias can re-arm a first-install initialization
    ; that arrived before the player was ready. StopProbe also stops the quest.
    Setup(True)
EndEvent

Event OnAliasShutdown()
    Shutdown()
EndEvent

; Quest and alias initialization can both reach Setup. On load, renew the
; event registrations and clock baseline without clearing saved history.
Function Setup(Bool rearm = False)
    If Enabled && Initialized && !rearm
        Return
    EndIf
    If !GetReference() || GetReference() != Game.GetPlayer()
        Return
    EndIf
    If SettingsVersion < 1
        NewFirst = True
        SettingsVersion = 1
    EndIf
    If !Initialized
        History = new Acquisition[0]
        Pending = new InventoryDelta[0]
        Initialized = True
    EndIf
    SyncSettings()
    Enabled = True
    Debug.OpenUserLog("NewInventoryProbe")
    AddInventoryEventFilter(None)
    RegisterForMenuOpenCloseEvent("PipboyMenu")
    RegisterForMenuOpenCloseEvent("Console")
    RegisterForMenuOpenCloseEvent("LoadingMenu")
    RegisterForMenuOpenCloseEvent("PauseMenu")
    UnregisterForExternalEvent("NewInventoryContainerControls063")
    UnregisterForExternalEvent("NewInventoryContainerRecent064")
    UnregisterForExternalEvent("NewInventoryContainerRecent065")
    RegisterForMenuOpenCloseEvent("ContainerMenu")
    RegisterForMenuOpenCloseEvent("BarterMenu")
    RegisterForMenuOpenCloseEvent("WorkshopMenu")
    RegisterForMenuOpenCloseEvent("ExamineMenu")
    RegisterForMenuOpenCloseEvent("SleepWaitMenu")
    LastAllowed = ClockCanRun()
    LastReal = Utility.GetCurrentRealTime()
    CancelTimer(1)
    StartTimer(0.5, 1)
    Debug.TraceUser("NewInventoryProbe", "SETUP v0.6.6 sticky-NEW active=" + ActiveSeconds + " batches=" + History.Length + " window_minutes=" + WindowMinutes + " identity=BASE_FORM_NATIVE_ACTION_ROWS clock=menu-boundary")
EndFunction

; The quest holds the MCM values. Keep the cached settings in range even
; when a console command or an older save supplied them.
Function SyncSettings()
    NewInventoryQuest config = GetOwningQuest() as NewInventoryQuest
    If !config
        Return
    EndIf
    config.InitializeConfig(WindowMinutes, NewFirst)
    WindowMinutes = config.RecentMinutes
    If WindowMinutes < 1
        WindowMinutes = 1
    ElseIf WindowMinutes > 1440
        WindowMinutes = 1440
    EndIf
    config.RecentMinutes = WindowMinutes
    If config.TabPosition < 0 || config.TabPosition > 1
        config.TabPosition = 0
    EndIf
    NewFirst = config.TabPosition == 0
    ShowItemAge = config.ShowItemAge
    OpenOnNew = config.OpenOnNew
    IncludeBottleCaps = config.IncludeBottleCaps
EndFunction

Function Shutdown()
    Enabled = False
    CancelTimer(1)
    RemoveAllInventoryEventFilters()
    ; Enabled rejects callbacks that were already queued before shutdown.
    UnregisterForExternalEvent("NewInventoryContainerRecent065")
    UnregisterForAllMenuOpenCloseEvents()
    If UI.IsMenuOpen("NewInventoryPreview")
        UI.CloseMenu("NewInventoryPreview")
    EndIf
    Debug.TraceUser("NewInventoryProbe", "STOP")
EndFunction

Event OnMenuOpenCloseEvent(String asMenuName, Bool abOpening)
    If !Enabled
        Return
    EndIf
    ; On open, settle the preceding active segment. On close, establish a
    ; fresh baseline so the time spent in the menu is excluded.
    Bool resumed = !abOpening && ClockCanRun()
    ApplyClockSample(Utility.GetCurrentRealTime(), abOpening, resumed)
    If asMenuName == "PipboyMenu"
        Debug.TraceUser("NewInventoryProbe", "PLAY_CLOCK pipboy_open=" + abOpening + " active=" + ActiveSeconds)
    EndIf
    ; A cached container movie keeps its controls between visits. Reuse
    ; that instance so a second set of buttons cannot intercept clicks.
    If asMenuName == "ContainerMenu"
        If abOpening && Enabled && UI.IsMenuOpen("ContainerMenu")
            RegisterForExternalEvent("NewInventoryContainerRecent065", "OnContainerProbeLayout")
            If UI.Get("ContainerMenu", "root1.NewInventoryContainerRecent.attached") as Bool
                If UI.IsMenuOpen("ContainerMenu")
                    Bool reused = UI.Invoke("ContainerMenu", "root1.NewInventoryContainerRecent.queueReopen") as Bool
                    Debug.TraceUser("NewInventoryProbe", "CONTAINER_RECENT_REUSE queued=" + reused)
                EndIf
            ElseIf UI.IsMenuOpen("ContainerMenu")
                Bool requested = UI.Load("ContainerMenu", "root1", "ContainerRecentProbe.swf", Self, "OnBridgeLoaded")
                Debug.TraceUser("NewInventoryProbe", "CONTAINER_RECENT_LOAD requested=" + requested)
            EndIf
        ElseIf !abOpening
            UnregisterForExternalEvent("NewInventoryContainerRecent065")
            Debug.TraceUser("NewInventoryProbe", "CONTAINER_RECENT_CLOSE")
        EndIf
    ElseIf asMenuName == "PipboyMenu"
        TabSession += 1
        If abOpening && Enabled
            ViewingMenu = asMenuName
            InstallTab(TabSession)
        ElseIf ViewingMenu == asMenuName
            Viewing = False
        EndIf
    EndIf
EndEvent

Event OnItemAdded(Form akBaseItem, Int aiItemCount, ObjectReference akItemReference, ObjectReference akSourceContainer)
    QueueDelta(akBaseItem, aiItemCount, True, akItemReference, akSourceContainer)
EndEvent

Event OnItemRemoved(Form akBaseItem, Int aiItemCount, ObjectReference akItemReference, ObjectReference akDestContainer)
    QueueDelta(akBaseItem, aiItemCount, False, akItemReference, akDestContainer)
EndEvent

Function QueueDelta(Form item, Int count, Bool added, ObjectReference itemRef, ObjectReference other)
    If !Enabled || !Initialized || !item || count <= 0
        Return
    EndIf
    SyncSettings()
    If IsExcludedItem(item)
        Return
    EndIf
    If Pending.Length >= 256
        QueueLost = True
        LostEvents += 1
        Return
    EndIf
    InventoryDelta delta = new InventoryDelta
    delta.Item = item
    delta.Count = count
    delta.Added = added
    If added
        ; An acquisition can arrive before a delayed gameplay timer.
        TickClock()
    EndIf
    delta.At = ActiveSeconds
    delta.ItemRef = itemRef
    delta.OtherContainer = other
    Pending.Add(delta)
    If UI.IsMenuOpen("ContainerMenu") && (UI.Get("ContainerMenu", "root1.NewInventoryContainerRecent.watchingRecent") as Bool)
        UI.Invoke("ContainerMenu", "root1.NewInventoryContainerRecent.invalidateRecent")
    EndIf
    RefreshWhileViewing()
EndFunction

Function RefreshWhileViewing()
    ; Inventory events can arrive while the Pip-Boy is paused. Update from the
    ; authoritative event ledger instead of waiting for the gameplay timer.
    If !Viewing || ViewingMenu != "PipboyMenu" || RefreshingView || Processing || Rendering || !UI.IsMenuOpen(ViewingMenu)
        Return
    EndIf
    If !(UI.Get(ViewingMenu, BridgePath() + ".ready") as Bool)
        Return
    EndIf
    RefreshingView = True
    Int session = TabSession
    Int passes = 0
    While Pending.Length > 0 && passes < 8 && session == TabSession && Enabled && Viewing && UI.IsMenuOpen(ViewingMenu)
        ProcessPending()
        RenderMenu()
        passes += 1
    EndWhile
    RefreshingView = False
EndFunction

Bool Function IsExcludedItem(Form item)
    If !item
        Return False
    EndIf
    ; Caps001 is the base-game currency form. Match identity, not translated name.
    Return !IncludeBottleCaps && item.GetFormID() == 0x0000000F
EndFunction

Bool Function ClockCanRun()
    Return !Utility.IsInMenuMode() && !UI.IsMenuOpen("PipboyMenu") && !UI.IsMenuOpen("LoadingMenu") && !UI.IsMenuOpen("NewInventoryPreview") && !UI.IsMenuOpen("Console")
EndFunction

; LastAllowed describes the interval that just ended. The new allowed
; value applies to the interval starting at realNow.
Function ApplyClockSample(Float realNow, Bool creditPriorSegment, Bool allowed)
    ; A previously queued sample can arrive after a more recent menu event.
    ; Setup establishes a new baseline on actual game loads.
    If realNow < LastReal
        Return
    EndIf
    If LastAllowed && creditPriorSegment
        ActiveSeconds += realNow - LastReal
    EndIf
    LastReal = realNow
    LastAllowed = allowed
EndFunction

Function TickClock()
    Bool allowed = ClockCanRun()
    ; Active samples can be more than two seconds apart under Papyrus load.
    ApplyClockSample(Utility.GetCurrentRealTime(), allowed, allowed)
EndFunction

Event OnTimer(Int aiTimerID)
    If aiTimerID != 1 || !Enabled
        Return
    EndIf
    TickClock()
    If !Processing && !Rendering && !RefreshingView
        Bool changed = Pending.Length > 0 || QueueLost
        ProcessPending()
        If changed && Viewing && UI.IsMenuOpen(ViewingMenu)
            RenderMenu()
        EndIf
    EndIf
    If Enabled
        StartTimer(0.5, 1)
    EndIf
    RefreshWhileViewing()
EndEvent

Function ProcessPending()
    ; Idle menu/timer passes have no acquisitions to apply. Reconcile still
    ; prunes the saved ledger before it is shown, and every real event prunes.
    If Processing || (Pending.Length == 0 && !QueueLost)
        Return
    EndIf
    Processing = True
    If QueueLost
        ; Losing an event invalidates quantity history. Reset instead of silently
        ; keeping a plausible-looking but unreliable NEW list.
        History = new Acquisition[0]
        Pending = new InventoryDelta[0]
        QueueLost = False
        StatusNote = "History reset after event queue overflow."
        Debug.TraceUser("NewInventoryProbe", "HISTORY_RESET queue_overflow lost=" + LostEvents)
    EndIf
    Prune()
    ; Process only this prefix. Events added during the loop stay queued
    ; for the next pass and keep their original timestamps.
    Int take = Pending.Length
    Int index = 0
    While index < take
        InventoryDelta delta = Pending[index]
        If delta.ItemRef
            ReferenceEvents += 1
        Else
            NoReferenceEvents += 1
        EndIf
        Debug.TraceUser("NewInventoryProbe", "DELTA add=" + delta.Added + " item=" + delta.Item + " count=" + delta.Count + " at=" + delta.At + " reference=" + delta.ItemRef + " other=" + delta.OtherContainer)
        If delta.Added
            If History.Length >= 512
                History.Remove(0)
                EvictedBatches += 1
                StatusNote = "Oldest acquisition batches omitted at the 512-batch limit."
            EndIf
            Acquisition batch = new Acquisition
            batch.Item = delta.Item
            batch.Count = delta.Count
            batch.At = delta.At
            History.Add(batch)
        Else
            SubtractRecent(delta.Item, delta.Count)
        EndIf
        index += 1
    EndWhile
    If take > 0
        Pending.Remove(0, take)
    EndIf
    Prune()
    Processing = False
EndFunction

; A removal identifies the base form, not the pickup it came from.
; Deduct from the newest batch first so older items still expire on time.
Function SubtractRecent(Form item, Int count)
    Int index = History.Length - 1
    While index >= 0 && count > 0
        Acquisition batch = History[index]
        If batch.Item == item
            Int removed = batch.Count
            If removed > count
                removed = count
            EndIf
            batch.Count -= removed
            count -= removed
        EndIf
        index -= 1
    EndWhile
EndFunction

Function Prune()
    ; Resolve the currency form once instead of calling GetFormID for every row.
    Form caps = None
    If !IncludeBottleCaps
        caps = Game.GetForm(0x0000000F)
    EndIf
    Float now = ActiveSeconds
    Int index = History.Length - 1
    While index >= 0
        Acquisition batch = History[index]
        If !batch.Item || batch.Item == caps || batch.Count <= 0 || now - batch.At >= 86400.0
            History.Remove(index)
        EndIf
        index -= 1
    EndWhile
EndFunction

Function ClearNew()
    If !Initialized || Processing
        Return
    EndIf
    ProcessPending()
    History = new Acquisition[0]
    StatusNote = "NEW cleared. Carried items were not changed."
    Debug.TraceUser("NewInventoryProbe", "CLEAR active=" + ActiveSeconds)
EndFunction

Function SetWindow(Int minutes = 60)
    If minutes < 1 || minutes > 1440
        Debug.TraceUser("NewInventoryProbe", "WINDOW_REJECTED minutes=" + minutes)
        Return
    EndIf
    WindowMinutes = minutes
    NewInventoryQuest config = GetOwningQuest() as NewInventoryQuest
    If config
        config.InitializeConfig(WindowMinutes, NewFirst)
        config.RecentMinutes = minutes
    EndIf
    Debug.TraceUser("NewInventoryProbe", "WINDOW minutes=" + minutes)
EndFunction

Function SetFirst(Int requestedPosition = 1)
    If requestedPosition < 0 || requestedPosition > 1
        Return
    EndIf
    NewFirst = requestedPosition == 1
    NewInventoryQuest config = GetOwningQuest() as NewInventoryQuest
    If config
        config.InitializeConfig(WindowMinutes, NewFirst)
        config.TabPosition = 1 - requestedPosition
    EndIf
    SettingsVersion = 1
    Debug.TraceUser("NewInventoryProbe", "POSITION_FIRST enabled=" + NewFirst)
EndFunction

Function Reconcile()
    ; Cap total tracked quantities at current carried counts. Never turn an
    ; unexplained increase into an acquisition with an invented timestamp.
    Form[] checked = new Form[0]
    Int[] excess = new Int[0]
    Int index = 0
    While index < History.Length
        Form item = History[index].Item
        If item
            Int slot = checked.Find(item)
            If slot < 0
                checked.Add(item)
                excess.Add(History[index].Count)
            Else
                excess[slot] += History[index].Count
            EndIf
        EndIf
        index += 1
    EndWhile
    index = 0
    Actor player = Game.GetPlayer()
    Bool hasExcess = False
    While index < checked.Length
        Int carried = player.GetItemCount(checked[index])
        excess[index] -= carried
        If excess[index] > 0
            hasExcess = True
            Debug.TraceUser("NewInventoryProbe", "RECONCILE item=" + checked[index] + " excess=" + excess[index] + " carried=" + carried)
        EndIf
        index += 1
    EndWhile
    ; When no stack is over its carried count, no batch needs correction.
    If hasExcess
        index = History.Length - 1
        While index >= 0
            Acquisition batch = History[index]
            Int slot = checked.Find(batch.Item)
            If slot >= 0 && excess[slot] > 0
                Int removed = batch.Count
                If removed > excess[slot]
                    removed = excess[slot]
                EndIf
                batch.Count -= removed
                excess[slot] -= removed
            EndIf
            index -= 1
        EndWhile
    EndIf
    Prune()
EndFunction

String Function BridgePath()
    Return "root1.NewInventoryTabBridge"
EndFunction

Function RenderMenu(Bool menuOpening = False)
    If Rendering || ViewingMenu != "PipboyMenu" || !Viewing || !Enabled
        Return
    EndIf
    Rendering = True
    RenderRows(TabSession, menuOpening)
    Rendering = False
    If Pending.Length > 0 && !RefreshingView
        RefreshWhileViewing()
    EndIf
EndFunction

; Opening or closing the Pip-Boy changes TabSession. An earlier call can
; resume after a wait, even if a different Pip-Boy session is now open.
Bool Function OwnsPipboy(Int session)
    Return Enabled && Viewing && session == TabSession && UI.IsMenuOpen("PipboyMenu")
EndFunction

Function RenderRows(Int session, Bool menuOpening)
    String menu = "PipboyMenu"
    String rootPath = BridgePath()
    If !OwnsPipboy(session) || !(UI.Get(menu, rootPath + ".ready") as Bool)
        Return
    EndIf
    Float started = Utility.GetCurrentRealTime()
    SyncSettings()
    Var[] beginArgs = new Var[5]
    beginArgs[0] = WindowMinutes
    beginArgs[1] = StatusNote + "  No-ref events: " + NoReferenceEvents + " | Ref events: " + ReferenceEvents + " | Lost: " + LostEvents + " | Evicted batches: " + EvictedBatches
    beginArgs[2] = NewFirst
    beginArgs[3] = ShowItemAge
    beginArgs[4] = menuOpening && OpenOnNew
    If !OwnsPipboy(session) || !(UI.Invoke(menu, rootPath + ".beginRows", beginArgs) as Bool)
        Return
    EndIf

    Float reconcileStarted = Utility.GetCurrentRealTime()
    Reconcile()
    Float reconciled = Utility.GetCurrentRealTime()
    If !OwnsPipboy(session)
        Return
    EndIf
    Form[] items = new Form[0]
    Int[] counts = new Int[0]
    Float[] ages = new Float[0]
    Float now = ActiveSeconds
    ; Read newest first so each form keeps the age of its latest pickup.
    ; Older batches add to the quantity until they expire individually.
    Float window = WindowMinutes * 60.0
    Int index = History.Length - 1
    While index >= 0
        Acquisition batch = History[index]
        Float age = now - batch.At
        If batch.Item && batch.Count > 0 && age < window
            Int slot = items.Find(batch.Item)
            If slot < 0
                items.Add(batch.Item)
                counts.Add(batch.Count)
                ages.Add(age)
            Else
                counts[slot] += batch.Count
            EndIf
        EndIf
        index -= 1
    EndWhile

    Float grouped = Utility.GetCurrentRealTime()
    Bool useBatches = UI.Get(menu, rootPath + ".supportsRowBatches") as Bool
    Bool sent = SendPipboyRows(session, rootPath, items, counts, ages, useBatches)
    If !sent && useBatches && OwnsPipboy(session)
        ; Discard any partially accepted batch before retrying the old route.
        useBatches = False
        beginArgs[4] = False
        If UI.Invoke(menu, rootPath + ".beginRows", beginArgs) as Bool
            sent = SendPipboyRows(session, rootPath, items, counts, ages, False)
        EndIf
    EndIf
    If !sent || !OwnsPipboy(session)
        Return
    EndIf
    Bool committed = UI.Invoke(menu, rootPath + ".finishRows") as Bool
    Float ended = Utility.GetCurrentRealTime()
    Debug.TraceUser("NewInventoryProbe", "TAB_COMMIT ok=" + committed + " phase=" + (UI.Get(menu, rootPath + ".phase") as String) + " actions=" + (UI.Get(menu, rootPath + ".actionStatus") as String) + " error=" + (UI.Get(menu, rootPath + ".lastError") as String))
    Debug.TraceUser("NewInventoryProbe", "TAB_TIMING batches=" + History.Length + " rows=" + items.Length + " bulk=" + useBatches + " reconcile_s=" + (reconciled - reconcileStarted) + " group_s=" + (grouped - reconciled) + " send_s=" + (ended - grouped) + " total_s=" + (ended - started))
EndFunction

; Keep the field order in sync with NewInventoryTabBridge.appendRows.
; Only the single-row call also sends the full carried count.
Bool Function SendPipboyRows(Int session, String rootPath, Form[] items, Int[] counts, Float[] ages, Bool useBatches)
    String menu = "PipboyMenu"
    Var[] batch = new Var[0]
    Var[] row = new Var[5]
    Actor player = Game.GetPlayer()
    Int index = 0
    While index < items.Length
        Form item = items[index]
        If useBatches
            batch.Add(item.GetName())
            batch.Add(counts[index])
            batch.Add(ages[index])
            batch.Add(item.GetFormID())
            ; Four rows per call. Keep the argument count small for Scaleform.
            If batch.Length == 16 || index == items.Length - 1
                If !OwnsPipboy(session) || !(UI.Invoke(menu, rootPath + ".appendRows", batch) as Bool)
                    Return False
                EndIf
                batch = new Var[0]
            EndIf
        Else
            If !OwnsPipboy(session)
                Return False
            EndIf
            row[0] = item.GetName()
            row[1] = counts[index]
            row[2] = player.GetItemCount(item)
            row[3] = ages[index]
            row[4] = item.GetFormID()
            If !(UI.Invoke(menu, rootPath + ".appendRow", row) as Bool)
                Return False
            EndIf
        EndIf
        index += 1
    EndWhile
    Return True
EndFunction

Function ShowNew()
    ; Keep the quest command available to callers of the original interface.
    If UI.IsMenuOpen("PipboyMenu")
        TabSession += 1
        ViewingMenu = "PipboyMenu"
        InstallTab(TabSession)
    Else
        Debug.Notification("Open Pip-Boy, then INV > NEW.")
    EndIf
EndFunction

Function ReportUI()
    If ViewingMenu != "PipboyMenu" || !UI.IsMenuOpen("PipboyMenu")
        Return
    EndIf
    String rootPath = BridgePath()
    String actionState = UI.Get(ViewingMenu, rootPath + ".actionStatus") as String
    Debug.TraceUser("NewInventoryProbe", "UI_REPORT menu=" + ViewingMenu + " actions=" + actionState + " recent_types=" + (UI.Get(ViewingMenu, rootPath + ".rowCount") as Int) + " native_rows=" + (UI.Get(ViewingMenu, rootPath + ".nativeRowCount") as Int) + " error=" + (UI.Get(ViewingMenu, rootPath + ".lastError") as String))
    Debug.Notification("NEW: " + actionState)
EndFunction

Function Refresh()
    ; Invalidate outstanding UI work and renew registrations without clearing history.
    Processing = False
    Viewing = False
    Opening = False
    Rendering = False
    RefreshingView = False
    TabSession += 1
    Setup(True)
    Debug.TraceUser("NewInventoryProbe", "UPGRADE_REFRESH v0.6.5")
EndFunction

; A cached movie may already be ready. Otherwise wait for the bridge to
; attach, then drain queued changes before sending the first set of rows.
Function InstallTab(Int session)
    String menu = ViewingMenu
    String rootPath = BridgePath()
    String movie = "NewInventoryTabBridge.swf"
    If menu != "PipboyMenu"
        Return
    EndIf
    Int attempts = 0
    If !Enabled || session != TabSession || !UI.IsMenuOpen(menu)
        Return
    EndIf
    Float started = Utility.GetCurrentRealTime()
    Viewing = True
    Bool ready = UI.Get(menu, rootPath + ".ready") as Bool
    If !ready
        Bool requested = UI.Load(menu, "root1", movie, Self, "OnBridgeLoaded")
        Debug.TraceUser("NewInventoryProbe", "TAB_LOAD menu=" + menu + " requested=" + requested)
        If !requested
            Viewing = False
            Return
        EndIf
    EndIf
    attempts = 0
    While !ready && attempts < 100 && Enabled && session == TabSession && UI.IsMenuOpen(menu)
        Utility.WaitMenuMode(0.1)
        ready = UI.Get(menu, rootPath + ".ready") as Bool
        attempts += 1
    EndWhile
    If ready && OwnsPipboy(session)
        Debug.TraceUser("NewInventoryProbe", "TAB_READY seconds=" + (Utility.GetCurrentRealTime() - started))
        attempts = 0
        While (Processing || Rendering) && attempts < 100 && OwnsPipboy(session)
            Utility.WaitMenuMode(0.05)
            attempts += 1
        EndWhile
        If !Processing && !Rendering && OwnsPipboy(session)
            ProcessPending()
            If OwnsPipboy(session)
                RenderMenu(True)
            EndIf
        EndIf
    ElseIf session == TabSession
        Debug.TraceUser("NewInventoryProbe", "TAB_NOT_READY session=" + session)
        Viewing = False
    EndIf
EndFunction

Function OnBridgeLoaded(Bool success, String menuName, String sourceVar, String destVar, String assetPath)
    ; UI.Load's documented five-argument callback. Readiness remains session
    ; checked by InstallTab; a late load callback cannot start a closed menu.
    Debug.TraceUser("NewInventoryProbe", "BRIDGE_LOADED ok=" + success + " menu=" + menuName + " asset=" + assetPath)
EndFunction

; Echo the request ID so the movie can discard a late reply. A busy
; response asks it to retry without treating the history as empty.
Function OnContainerProbeLayout(String summary, Int request)
    Debug.TraceUser("NewInventoryProbe", "CONTAINER_RECENT_EVENT " + summary)
    If summary != "request" || request <= 0 || !Enabled || !UI.IsMenuOpen("ContainerMenu")
        Return
    EndIf
    Var[] args = new Var[3]
    args[0] = request
    args[1] = "busy"
    args[2] = ShowItemAge
    If !Processing && !Rendering && !RefreshingView
        SyncSettings()
        ProcessPending()
        args[1] = BuildContainerRecentSnapshot()
        args[2] = ShowItemAge
    EndIf
    If UI.IsMenuOpen("ContainerMenu")
        Bool accepted = UI.Invoke("ContainerMenu", "root1.NewInventoryContainerRecent.acceptRecent", args) as Bool
        Debug.TraceUser("NewInventoryProbe", "CONTAINER_RECENT_REPLY request=" + request + " accepted=" + accepted)
    EndIf
EndFunction

; Send up to 96 distinct forms as FormID,count,ageSeconds records
; separated by semicolons. The caps counter has no transferable row.
; Keep this format and limit in sync with ContainerRecentProbe.acceptRecent.
String Function BuildContainerRecentSnapshot()
    ; Sample when NEW is selected or an inventory change invalidates its rows.
    Form[] items = new Form[0]
    Int[] counts = new Int[0]
    Int[] ages = new Int[0]
    Int index = History.Length - 1
    Float now = ActiveSeconds
    While index >= 0
        Acquisition batch = History[index]
        Float age = now - batch.At
        If batch.Item && batch.Item.GetFormID() != 15 && batch.Count > 0 && age >= 0 && age < WindowMinutes * 60.0
            Int slot = items.Find(batch.Item)
            If slot >= 0
                counts[slot] += batch.Count
            ElseIf items.Length < 96
                items.Add(batch.Item)
                counts.Add(batch.Count)
                ages.Add(age as Int)
            EndIf
        EndIf
        index -= 1
    EndWhile
    String packed = ""
    index = 0
    While index < items.Length
        Int carried = Game.GetPlayer().GetItemCount(items[index])
        Int count = counts[index]
        If count > carried
            count = carried
        EndIf
        If count > 0
            If packed != ""
                packed += ";"
            EndIf
            packed += items[index].GetFormID() + "," + count + "," + ages[index]
        EndIf
        index += 1
    EndWhile
    Return packed
EndFunction
