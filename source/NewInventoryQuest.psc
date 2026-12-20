Scriptname NewInventoryQuest extends Quest

; MCM edits these saved quest properties directly. No MCM helper scripts or
; shared files are shipped. Settings initialize once from the player alias.
Int Property ConfigVersion = 0 Auto
Int Property RecentMinutes = 60 Auto
Int Property TabPosition = 0 Auto
Bool Property ShowItemAge = True Auto
Bool Property OpenOnNew = False Auto
Bool Property IncludeBottleCaps = False Auto

; Import the alias settings only once. MCM stores First as 0 and Last as 1,
; so copying the old Boolean directly would reverse the tab position.
Function InitializeConfig(Int priorMinutes, Bool priorFirst)
    If ConfigVersion < 1
        RecentMinutes = priorMinutes
        TabPosition = 1
        If priorFirst
            TabPosition = 0
        EndIf
        ShowItemAge = True
        OpenOnNew = False
        IncludeBottleCaps = False
        ConfigVersion = 1
    EndIf
EndFunction

; Alias 0 is the player in RecentlyAcquired.esp. Both installer options
; expose the same commands here and supply their own player script.
Event OnQuestInit()
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.Setup()
    EndIf
EndEvent

Function ShowNew()
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.ShowNew()
    EndIf
EndFunction

; Clear the tracking history only. Inventory changes come from the game.
Function ClearNew()
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.ClearNew()
        Debug.Notification("NEW history cleared. Carried items were not changed.")
    EndIf
EndFunction

Function SetWindow(Int minutes = 60)
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.SetWindow(minutes)
    EndIf
EndFunction

Function SetFirst(Int enabled = 1)
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.SetFirst(enabled)
    EndIf
EndFunction

; Stop listening for inventory events before the quest releases its alias.
Function StopProbe()
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.Shutdown()
    EndIf
    Stop()
EndFunction

Function Refresh()
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.Refresh()
    EndIf
EndFunction

Function ReportUI()
    NewInventoryPlayer tracker = GetAlias(0) as NewInventoryPlayer
    If tracker
        tracker.ReportUI()
    EndIf
EndFunction
