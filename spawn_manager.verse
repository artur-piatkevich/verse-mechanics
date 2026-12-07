using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /Verse.org/SceneGraph }
using { /Fortnite.com/Characters }
using { /UnrealEngine.com/Temporary/UI }
using { /Fortnite.com/UI }
using { /Verse.org/Colors }
using { GameCharacters }
using. Scripts.Manager.Hotbar
using. AgentManager
using. AgentManager.AgentUtility
using. EventManager
using. Persistence

using. Components
using { Helper }
using { /Fortnite.com/Marketplace }
using. Manager.EntitlementFolder

HeightMapMin : float = -60.0
HeightMapMax : float = 90000.0

PersistenceLoadTimeoutSeconds : float = 10.0

PersistenceLoadAbsoluteCapSeconds : float = 60.0

AutoSaveIntervalSeconds : float = 45.0

BlockedPlayerCodes<public> : []string = array{
}

CurrentModerationWipeVersion<public> : int = 1

ShowOfflineEarningsUI(Agent : agent, AgentData : agent_data, OfflineEarnings : float)<suspends>:void =
    Sleep(1.0)
    if:
        P := player[Agent]
        PlayerUI := GetPlayerUI[P]
    then:
        UI := WBP.SpeedShop.WBP_Speed_Shop2:
            OfflineCash := CreateMessage("$" + Abbreviate(OfflineEarnings, 1, false))
            OfflineCash10x := CreateMessage("$" + Abbreviate(OfflineEarnings * 10.0, 1, false))
        PlayerUI.AddWidget(UI, player_ui_slot{InputMode := ui_input_mode.All})
        PlayerUI.SetFocus(UI)
        var Multiplier : float = 1.0
        race:
            block:
                UI.CloseButton.Await()
            block:
                UI.OfflineNormal.Await()
            block:
                loop:
                    UI.Offline10x.Await()
                    PurchaseResult := BuyOffer(P, ExampleOffers.offline_10x{})
                    if (PurchaseResult?):
                        ConsumeEntitlement(P, Entitlements.offline_10x, ?Count := 1)
                        set Multiplier = 10.0
                        break
        PlayerUI.RemoveWidget(UI)
        Granted := OfflineEarnings * Multiplier
        set AgentData.BasicResources.Money += Granted
        AgentData.UpdateDisplayedCurrency(resource_type.Cash)
        GetEvent().AudioEvents.SuccessAudioEvent.Signal(Agent)
        SpawnNotification(Agent, notification_type.Success, "Collected $" + Abbreviate(Granted, 1, false) + " in offline earnings!")
    else:
        set AgentData.BasicResources.Money += OfflineEarnings
        AgentData.UpdateDisplayedCurrency(resource_type.Cash)

MakeLoadingLabel(LabelColor : color, LabelSize : float):text_block=
    text_block:
        DefaultText := CreateMessage("Loading your progress...")
        DefaultTextColor := LabelColor
        DefaultTextSize := LabelSize

MakeLoadingTextWidget():overlay=
    LoadingYellow : color = MakeColorFromHex("#FFD200")
    OutlineBlack : color = MakeColorFromHex("#000000")
    LabelSize : float = 50.0
    OutlineWidth : float = 6.0

    Stack : overlay = overlay{}
    OutlineOffsets : []margin = array:
        margin{ Left := OutlineWidth }
        margin{ Right := OutlineWidth }
        margin{ Top := OutlineWidth }
        margin{ Bottom := OutlineWidth }
        margin{ Left := OutlineWidth, Top := OutlineWidth }
        margin{ Right := OutlineWidth, Top := OutlineWidth }
        margin{ Left := OutlineWidth, Bottom := OutlineWidth }
        margin{ Right := OutlineWidth, Bottom := OutlineWidth }
    for (Off : OutlineOffsets):
        Stack.AddWidget(overlay_slot{
            Widget := MakeLoadingLabel(OutlineBlack, LabelSize)
            HorizontalAlignment := horizontal_alignment.Center
            VerticalAlignment := vertical_alignment.Center
            Padding := Off
        })
    Stack.AddWidget(overlay_slot{
        Widget := MakeLoadingLabel(LoadingYellow, LabelSize)
        HorizontalAlignment := horizontal_alignment.Center
        VerticalAlignment := vertical_alignment.Center
    })

    Root : overlay = overlay{}
    Root.AddWidget(overlay_slot{
        Widget := Stack
        HorizontalAlignment := horizontal_alignment.Center
        VerticalAlignment := vertical_alignment.Bottom
        Padding := margin{ Bottom := 200.0 }
    })
    Root

ShowPersistDiagnostic(Agent : agent, Tag : string):void=
    if (AgentData := GetAgentData[Agent], AgentData.IsAdmin?):
        SpawnNotification(Agent, notification_type.Info, "[{Tag}] Rebirth={AgentData.BasicResources.RebirthLevel} Money={Abbreviate(AgentData.BasicResources.Money, 1, false)} Seq={AgentData.SaveSeq} LoadedSeq={AgentData.LoadedSaveSeq} Refused={AgentData.SaveRefusals}")

ShowJoinPersistDiagnostic(Agent : agent)<suspends>:void=
    Sleep(2.0)
    ShowPersistDiagnostic(Agent, "LOAD")

spawn_manager<public> := class(creative_device):
    @editable Spawners : []player_spawner_device = array{}
    @editable DebugResetProgressButton : button_device = button_device{}

    OnBegin<override>():void=
        if(set AgentMap[GetSession()] = map{}):
        InitializeSpawners()
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)
        DebugResetProgressButton.InteractedWithEvent.Subscribe(OnDebugResetProgress)

    OnDebugResetProgress(Agent : agent):void=
        if (AD := GetAgentData[Agent], AD.IsAdmin?, WipePlayerProgress[Agent]):
            SpawnNotification(Agent, notification_type.Info, "[DEBUG] Progress wiped. Rejoin to apply the reset.")

    OnEnd<override>():void=
        for:
            AllAgent : GetAgentMap[]
        do:
            if (Agent := agent[AllAgent.Player]):
                if (SaveData[Agent]) {}

        if. set AgentMap[GetSession()] = map{}

    InitializeSpawners():void=
        for(Spawner:Spawners):
            SpawnedAgent := Spawner.SpawnedEvent.Subscribe(OnPlayerSpawned)

    OnPlayerSpawned(Agent: agent):void=
        if(GetAgentData[Agent]):
            OnPlayerRespawn(Agent)
            UpdateSpeed(Agent)
            spawn{RespawnTutorialArrow(Agent)}
            return

        if(Player := player[Agent]):
            if (FortChar := Agent.GetFortCharacter[]):
                FortChar.SetMaxShield(100.0)
                spawn{UpdateHeight(Agent)}
            spawn{ InitJoiningPlayer(Agent, Player) }

    PlayerStillInSession(Player : player)<transacts><decides>:void=
        var Present : logic = false
        for (P : GetPlayspace().GetPlayers()):
            if (P = Player):
                set Present = true
        Present?

    AwaitPersistenceLoaded(Player : player)<suspends>:?persistent_player_data=
        var Found : ?persistent_player_data = false
        var Waited : float = 0.0
        var WallWaited : float = 0.0
        loop:
            if (PlayerStillInSession[Player]):
                if (Saved := GetPlayerSavedStats[Player]):
                    set Found = option{Saved}
                    break
                set Waited += 0.25
            if (Waited >= PersistenceLoadTimeoutSeconds):
                break
            set WallWaited += 0.25
            if (WallWaited >= PersistenceLoadAbsoluteCapSeconds):
                break
            Sleep(0.25)
        Found

    InitJoiningPlayer(Agent : agent, Player : player)<suspends>:void=
        var LoadingWidget : ?overlay = false
        if (PlayerStillInSession[Player], not GetPlayerSavedStats[Player], PlayerUI := GetPlayerUI[Player]):
            W := MakeLoadingTextWidget()
            PlayerUI.AddWidget(W, player_ui_slot{InputMode := ui_input_mode.None})
            set LoadingWidget = option{W}

        var MaybeSaved : ?persistent_player_data = false
        var Departed : logic = false
        race:
            block:
                set MaybeSaved = AwaitPersistenceLoaded(Player)
            block:
                loop:
                    LeftData := GetEvent().PlayerLeaveEvent.Await()
                    if (LeftData.Player = Player):
                        set Departed = true
                        break

        if (W := LoadingWidget?, PlayerUI := GetPlayerUI[Player]):
            PlayerUI.RemoveWidget(W)

        if (Departed?):
            return

        NewAgentData : agent_data = if (SavedStats := MaybeSaved?):
            GetPersistentData(Player, SavedStats)
        else:
            agent_data{Player := Player}

        if (MaybeSaved?):
            set NewAgentData.IsLoadedFromRealData = true
        else:
            set NewAgentData.WasDefaultLoad = true

        set NewAgentData.PlaytimeRewards.JoinTime = GetSecondsSinceEpoch()

        if(not GetAgentData[Agent], set AgentMap[GetSession()][Agent] = NewAgentData):
            if:
                SavedStats := MaybeSaved?
                SavedStats.BasicResources.LastSaveEpoch > 0.0
                RawOffline := GetSecondsSinceEpoch() - SavedStats.BasicResources.LastSaveEpoch
                RawOffline > 0.0
            then:
                # Cap elapsed time before applying the saved income rate and offline multiplier.
                CappedOffline := if (RawOffline > OfflineEarningsCapSeconds) then OfflineEarningsCapSeconds else RawOffline
                OfflineEarnings := SavedStats.BasicResources.OfflineIncomePerSecond * CappedOffline * OfflineEarningsRate
                if (OfflineEarnings > 0.0):
                    spawn{ShowOfflineEarningsUI(Agent, NewAgentData, OfflineEarnings)}
            spawn. AsyncInitAgent(NewAgentData)
            GetEvent().PlayerStatsInitializedEvent.Signal(NewAgentData)

    ResolveNewPlayerClassification(AgentData : agent_data)<suspends>:void=
        var GraceWaited : float = 0.0
        var GraceWall : float = 0.0
        var RecordAppeared : logic = false
        loop:
            if (PlayerStillInSession[AgentData.Player]):
                if (GetPlayerSavedStats[AgentData.Player]):
                    set RecordAppeared = true
                    break
                set GraceWaited += 0.5
            if (GraceWaited >= 10.0 or GraceWall >= 30.0):
                break
            set GraceWall += 0.5
            Sleep(0.5)
        if (RecordAppeared?):
            if (PlayerStillInSession[AgentData.Player], A := agent[AgentData.Player]):
                SpawnNotification(A, notification_type.Warning, "Your save could not be loaded - progress this session will NOT be saved. Please rejoin to restore your progress.")
            return
        var UpgradeAttempt : int = 0
        var UpgradeDone : logic = false
        loop:
            if (UpgradeDone? or UpgradeAttempt >= 20):
                break
            if (PlayerStillInSession[AgentData.Player], Agent := agent[AgentData.Player]):
                var ForeignRecord : logic = false
                if (Saved := GetPlayerSavedStats[AgentData.Player], Saved.PlayerCode <> AgentData.PlayerCode):
                    set ForeignRecord = true
                if (not ForeignRecord?):
                    set AgentData.IsLoadedFromRealData = true
                if (SaveData[Agent]) {}
                set UpgradeDone = true
            else:
                Sleep(0.5)
            set UpgradeAttempt += 1

    AutoSaveLoop(AgentData : agent_data)<suspends>:void=
        var ConsecutiveMisses : int = 0
        race:
            loop:
                Sleep(AutoSaveIntervalSeconds)
                if (PlayerStillInSession[AgentData.Player]):
                    set ConsecutiveMisses = 0
                    if (AgentData.IsLoadedFromRealData?):
                        if (A := agent[AgentData.Player], SaveData[A]) {}
                    else if:
                        Saved := GetPlayerSavedStats[AgentData.Player]
                        Saved.PlayerCode <> ""
                        A := agent[AgentData.Player]
                    then:
                        SpawnNotification(A, notification_type.Warning, "Your save could not be loaded - progress this session will NOT be saved. Please rejoin to restore your progress.")
                else:
                    set ConsecutiveMisses += 1
                    if (ConsecutiveMisses >= 2):
                        break
            AgentData.PlayerEvents.PlayerLeaveEvent.Await()

    UpdateHeight(Agent: agent)<suspends>:void=
        if (FortChar := Agent.GetFortCharacter[]):
            var LastHeight : float = -99999.0
            race:
                loop:
                    Height := FortChar.GetTransform().Translation.Z

                    HeightDiff := if (Height > LastHeight) then Height - LastHeight else LastHeight - Height
                    if (HeightDiff > 50.0):
                        FortChar.SetShield(RemapHeight(Height))
                        if (AgentData := GetAgentData[Agent]):
                            set AgentData.BasicResources.HeightBaseEarningsMulti = RemapHeightToEarningsMultiplier(Height)
                            AgentData.UpdateDisplayedCurrency(resource_type.HeightMulti)
                        set LastHeight = Height
                    Sleep(1.5)
                block:
                    loop:
                        LeavingAgent := GetEvent().PlayerLeaveEvent.Await()
                        if (LeavingAgent.Player = player[Agent]):
                            return

    RemapHeight(Height:float):float=
        MinValue := 0.0
        MaxValue := 100.0

        if (Height < HeightMapMin):
            return MinValue
        else if (Height > HeightMapMax):
            return MaxValue
        else:
            return ((Height - HeightMapMin) / (HeightMapMax - HeightMapMin)) * (MaxValue - MinValue) + MinValue

    RemapHeightToEarningsMultiplier(Height:float):float=
        MinValue := 1.0
        MaxValue := 10.0

        if (Height <= HeightMapMin):
            return MinValue
        else if (Height >= HeightMapMax):
            return MaxValue
        else:
            return ((Height - HeightMapMin) / (HeightMapMax - HeightMapMin)) * (MaxValue - MinValue) + MinValue

    OnPlayerRespawn(Agent: agent):void=
        if:
            AgentData := GetAgentData[Agent]
            FortChar := Agent.GetFortCharacter[]
            FortEntity := FortChar.GetEntity[]
            SimEntity := FortEntity.GetSimulationEntity[]
        then:
            set AgentData.IsBeingCaught = false
            FortChar.ReleaseFromStasis()
            RemoveHoldingEntity(Agent)
            var MaybeOwnedBase : ?base_component = false
            for (BaseComponent : SimEntity.FindDescendantComponents(base_component)):
                if (Owner := BaseComponent.BaseOwner?, Owner = Agent):
                    set MaybeOwnedBase = option{BaseComponent}

            if (OwnedBase := MaybeOwnedBase?):
                OwnedBase.TeleportOwnerToBase()

            if:
                HoldingSlot := AgentData.GetCurrentHoldingHotbarSlot()?
            then:
                HoldingSlot.MakeHoldingHotbarSlot(Agent)

            AddVipIcon(Agent)

            if (PlayerMusicEntity := AgentData.MusicEntity?):
                PlayerMusicEntity.RemoveFromParent()
                set AgentData.MusicEntity = false
            InitMusic(Agent, false)
            RemoveScrollEntity(Agent)
            InitScroll(Agent, false)
            Interface.Settings.ApplySettingsOnJoin(Agent)

            if (OwnedBase := MaybeOwnedBase?):
                OwnedBase.TeleportOwnerToBase()
                if:
                    HoldingSlot2 := AgentData.GetCurrentHoldingHotbarSlot()?
                    HoldingItem2 := HoldingSlot2.CurrentHotbarItem?
                    HoldingItem2.IsCarryable?
                then:
                    HoldingSlot2.MakeHoldingHotbarSlot(Agent)

    AsyncInitAgent(AgentData:agent_data)<suspends>:void=
        Sleep(0.0)
        AwaitGameReady()
        AgentData.BackGrantOwedCollectionSkins()
        var NeedsCodeSave : logic = false
        if (AgentData.PlayerCode = ""):
            set AgentData.PlayerCode = GeneratePlayerCode()
            set NeedsCodeSave = true
        AgentData.InitializeBase(AgentData.Player)
        if (NeedsCodeSave?):
            if (AgentData.IsLoadedFromRealData?):
                if (PlayerStillInSession[AgentData.Player], Agent := agent[AgentData.Player], SaveData[Agent]) {}
            else:
                spawn{ ResolveNewPlayerClassification(AgentData) }
        if:
            AgentData.ModerationWipeVersion < CurrentModerationWipeVersion
            BlockedPlayerCodes.Find[AgentData.PlayerCode]
            OwnedBase := AgentData.OwnedBase?
            PlayerStillInSession[AgentData.Player]
            WipeAgent := agent[AgentData.Player]
        then:
            AgentData.ClearInventoryCharacters()
            AgentData.EmptyAllCharacterHotbarSlots(WipeAgent)
            for (Slot : OwnedBase.AllSlots):
                if (Slot.CurrentCharacter?):
                    Slot.RemoveSlotContent()
            set AgentData.ModerationWipeVersion = CurrentModerationWipeVersion
            if (SaveData[WipeAgent]) {}
        ActivateAllPlayerReferences()
        spawn{ ReassertAllBasesSlotButtons() }
        spawn{ ReassertAllBasesBillboards() }
        spawn{ ReassertAllBasesHomeIcons() }
        InitTimer(AgentData.Player)
        InitMusic(AgentData.Player, true)
        InitScroll(AgentData.Player, true)
        if (Agent := agent[AgentData.Player]):
            UpdateSpeed(Agent)
            Interface.Settings.ApplySettingsOnJoin(Agent)
            spawn{CheckDailyRewardNotification(Agent, AgentData)}
            StartTutorialSteps(Agent)
            spawn{ AutoSaveLoop(AgentData) }
            spawn{ ShowJoinPersistDiagnostic(Agent) }

        sync:
            AgentData.InitializeUI()
            AgentData.InitializeEvents()
            if (Agent := agent[AgentData.Player]):
                AwaitElimination(Agent, AgentData)

    OnPlayerLeft(Agent : agent):void=
        if:
            Player := player[Agent]
            AgentData := AgentMap[GetSession()][Agent]
        then:
            if (SaveData[Agent]) {}

            RequeueCarriedSlotsForLeave(AgentData)

            set AgentData.IsBeingCaught = false
            if (FortChar := Agent.GetFortCharacter[]):
                FortChar.ReleaseFromStasis()

            if (HoldingSlot := AgentData.GetCurrentHoldingHotbarSlot()?):
                HoldingSlot.RemoveHoldingHotbarSlot(Agent)
            RemoveHoldingEntity(Agent)

            ResetBaseForAgent(Agent)
            RemoveSlapEntity(Agent)
            RemoveVipEntity(Agent)
            RemoveMusicEntity(Agent)
            RemoveScrollEntity(Agent)

            var NewAgentMap : [agent]agent_data = map{}
            for (Key -> Value : AgentMap[GetSession()], Key <> Agent):
                if{set NewAgentMap[Key] = Value}
            if(set AgentMap[GetSession()] = NewAgentMap):

            GetEvent().PlayerLeaveEvent.Signal(agent_data{Player := Player})
            AgentData.PlayerEvents.PlayerLeaveEvent.Signal()
        else:
            ResetBaseForAgent(Agent)
            if (Player := player[Agent]):
                GetEvent().PlayerLeaveEvent.Signal(agent_data{Player := Player})

    ResetBaseForAgent(Agent : agent):void=
        if:
            SimEntity := GetSimulationEntity[]
        then:
            for (BaseComponent : SimEntity.FindDescendantComponents(base_component)):
                if (Owner := BaseComponent.BaseOwner?, Owner = Agent):
                    BaseComponent.ResetBase()
        if (AgentData := GetAgentData[Agent]):
            set AgentData.OwnedBase = false

    ReassertAllBasesSlotButtons()<suspends>:void=
        Sleep(1.0)
        if (SimEntity := GetSimulationEntity[]):
            for (BaseComponent : SimEntity.FindDescendantComponents(base_component)):
                if (BaseComponent.BaseOwner?):
                    BaseComponent.ReassertAllSlotButtonsNow()
                Sleep(0.05)

    ReassertAllBasesBillboards()<suspends>:void=
        for (PassDelay : array{1.0, 2.0, 4.0}):
            Sleep(PassDelay)
            if (SimEntity := GetSimulationEntity[]):
                for (BaseComponent : SimEntity.FindDescendantComponents(base_component)):
                    if (BaseComponent.BaseOwner?):
                        spawn{ BaseComponent.ForceBillboardRefresh() }
                    Sleep(0.05)

    ReassertAllBasesHomeIcons()<suspends>:void=
        for (PassDelay : array{1.0, 2.0, 4.0}):
            Sleep(PassDelay)
            if (SimEntity := GetSimulationEntity[]):
                for (BaseComponent : SimEntity.FindDescendantComponents(base_component)):
                    if (BaseComponent.BaseOwner?):
                        spawn{ BaseComponent.ForceHomeIconRefresh() }
                    Sleep(0.05)

    ActivateAllPlayerReferences():void=
        if (SimEntity := GetSimulationEntity[]):
            for (BaseComponent : SimEntity.FindDescendantComponents(base_component)):
                if (BaseComponent.BaseOwner?):
                    BaseComponent.ActivatePlayerReference()
                    BaseComponent.ReassertHomeIconNow()
                    BaseComponent.ReassertBillboardNow()

RemoveSlapEntity(Agent : agent):void=
    if (AgentData := GetAgentData[Agent], SlapEntity := AgentData.SlapEntity?):
        SlapEntity.RemoveFromParent()
        set AgentData.SlapEntity = false

RemoveVipEntity(Agent : agent):void=
    if (AgentData := GetAgentData[Agent], VipEntity := AgentData.VipEntity?):
        VipEntity.RemoveFromParent()
        set AgentData.VipEntity = false

AwaitElimination(Agent: agent, AgentData: agent_data)<suspends>:void=
    race:
        block:
            loop:
                if (FortChar := Agent.GetFortCharacter[]):
                    FortChar.EliminatedEvent().Await()
                    OnPlayerEliminated(Agent)
                else:
                    Sleep(1.0)
        AgentData.PlayerEvents.PlayerLeaveEvent.Await()

CheckDailyRewardNotification(Agent: agent, AgentData: agent_data)<suspends>:void=
    Sleep(3.0)

OnPlayerEliminated(Agent: agent):void=
    if (AgentData := GetAgentData[Agent]):
        Agent.ForceClearChaseUI()
        set AgentData.IsBeingCaught = false
        if (FortChar := Agent.GetFortCharacter[]):
            FortChar.ReleaseFromStasis()
        if (AgentData.IsCarryingCharacter[]):
            DropCharacter(Agent)
        else if:
            HoldingSlot := AgentData.GetCurrentHoldingHotbarSlot()?
        then:
            HoldingSlot.RemoveHoldingHotbarSlot(Agent)

        if (PlayerSlapEntity := AgentData.SlapEntity?):
            PlayerSlapEntity.RemoveFromParent()
            set AgentData.SlapEntity = false

        if (PlayerVipEntity := AgentData.VipEntity?):
            PlayerVipEntity.RemoveFromParent()
            set AgentData.VipEntity = false
