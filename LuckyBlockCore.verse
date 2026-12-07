using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/FortPlayerUtilities }
using { /Fortnite.com/Game }
using { /Fortnite.com/Playspaces }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/Diagnostics }
using { /UnrealEngine.com/Temporary/SpatialMath }

LBText<localizes>(Value:string) : message = "{Value}"
CountdownMessage<localizes>(Value:string) : message = "{Value}"

lobby_wait_display := interface:
    ShowWaitScreenForAll(PlayerCount:int, RequiredCount:int):void
    HideWaitScreenForAll():void

next_item_display := interface:
    ShowNextItemTimer(P:player, SecondsLeft:int):void
    HideNextItemTimerForAll():void
    RemoveNextItemPlayer(P:player):void

var PillarTestDummies : weak_map(session, []vector3) = map{}

pillar_spawn_claim := class:
    Claimant : player
    Position : vector3
    ExpiresAt : float

var PillarSpawnClaims : weak_map(session, []pillar_spawn_claim) = map{}

PillarSpawnClaimSeconds : float = 1.0

PillarSpawnLiftCm : float = 100.0

PillarRetryNudgeCm : float = 60.0

var RespawnTurnTaken : weak_map(session, logic) = map{}

PeriodicGrantsPerTick : int = 3

lucky_block_pillar := class<concrete>:
    @editable PillarId : int = 0
    @editable PillarTeleporter : teleporter_device = teleporter_device{}
    @editable PillarCosmeticAnchorProp : creative_prop = creative_prop{}

LuckyBlockPlayerData := class:
    var Gold : int = 0
    var Kills : int = 0
    var Wins : int = 0
    var AssignedPillarId : int = -1
    var Eliminated : logic = false

LuckyBlockCore := class(creative_device):

    @editable PillarList : []lucky_block_pillar = array{}
    @editable PillarBarriers : []barrier_device = array{}

    @editable AvoidOccupiedPillars : logic = true
    @editable PillarOccupiedRadius : float = 600.0

    @editable RandomProps : []creative_prop_asset = array{}
    @editable RandomPropSpawnEverySeconds : float = 10.0

    @editable PeriodicItemGranter : item_granter_device = item_granter_device{}
    @editable PeriodicGrantEverySeconds : int = 6
    @editable PeriodicGranterUsesGrantOnCycle : logic = true

    @editable MaterialItemGranter : item_granter_device = item_granter_device{}
    @editable MaterialGrantEverySeconds : int = 30
    @editable MaterialGranterUsesGrantOnCycle : logic = true

    @editable AirdropSpawner : supply_drop_spawner_device = supply_drop_spawner_device{}
    @editable AirdropEverySeconds : int = 120
    @editable AirdropReplacePrevious : logic = true

    @editable PlayerSpawners : []player_spawner_device = array{}
    @editable FallEliminationVolume : damage_volume_device = damage_volume_device{}
    @editable PlayersLeftHud : hud_message_device = hud_message_device{}

    @editable StormController : basic_storm_controller_device = basic_storm_controller_device{}
    @editable LobbyStormController : basic_storm_controller_device = basic_storm_controller_device{}

    @editable EconomyManager : LuckyBlockEconomy = LuckyBlockEconomy{}
    @editable Persistence : LuckyBlockPersistence = LuckyBlockPersistence{}

    @editable InstantRespawn : logic = true
    @editable InstantRespawnDelaySeconds : float = 0.1

    var PlayerData : [player]LuckyBlockPlayerData = map{}
    var MatchRunning : logic = false
    var MatchStateToken : int = 0

    var GrantTimerUIByPlayer : [player]grant_timer_ui = map{}
    var SpawnedRandomPropByAnchorIndex : [int]creative_prop = map{}
    var EliminationSubscribedByPlayer : [player]logic = map{}

    var WaitScreen : ?lobby_wait_display = false

    var NextItemDisplay : ?next_item_display = false

    Debug(Message:string):void=
        Print("[LuckyBlockCore] {Message}")

    RegisterWaitScreen(Display:lobby_wait_display):void=
        set WaitScreen = option{Display}
        Debug("Lobby wait screen registered | never shown in Infinite Pillars")

    RegisterNextItemDisplay(Display:next_item_display):void=
        set NextItemDisplay = option{Display}
        HideLegacyGrantTimer()
        Debug("Next item display registered | code-built countdown suppressed")

    OnBegin<override>()<suspends>:void=
        for (Spawner : PlayerSpawners):
            Spawner.SpawnedEvent.Subscribe(OnPlayerSpawned)

        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerAdded)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerRemoved)
        FallEliminationVolume.AgentEntersEvent.Subscribe(OnPlayerFell)

        StartInfinitePillars()

        for (P : GetPlayspace().GetPlayers()):
            OnPlayerAdded(P)

    StartInfinitePillars():void=
        set MatchRunning = true
        set MatchStateToken = MatchStateToken + 1

        StormController.DestroyStorm()
        LobbyStormController.DestroyStorm()
        DisableAllPillarBarriers()

        StartRandomPropLoop()
        StartPeriodicGrantLoop()
        StartAirdropLoop()
        StartSpawnerGateLoop()
        UpdatePlayersLeftHud()
        Debug("Infinite Pillars started")

    OnPlayerAdded(NewPlayer:player):void=
        EnsurePlayerData(NewPlayer)
        EconomyManager.EnsurePlayerData(NewPlayer)
        UpdatePlayersLeftHud()
        spawn:
            WatchDeaths(NewPlayer)

    WatchDeaths(P:player)<suspends>:void=
        race:
            DeathLoop(P)
            WaitUntilPlayerLeaves(P)

    DeathLoop(P:player)<suspends>:void=
        loop:
            if (Char := P.GetFortCharacter[], Char.IsActive[]):
                Result := Char.EliminatedEvent().Await()
                MarkPlayerEliminated(P)
            else:
                Sleep(0.0)

    WaitUntilPlayerLeaves(P:player)<suspends>:void=
        loop:
            Sleep(1.0)
            if (not P.IsActive[]):
                return

    OnPlayerRemoved(LeavingPlayer:player):void=
        RemovePlayerData(LeavingPlayer)
        RemoveGrantTimerFor(LeavingPlayer)
        UpdatePlayersLeftHud()

    OnPlayerSpawned(Agent:agent):void=
        if (P := player[Agent]):
            EnsurePlayerData(P)
            EconomyManager.EnsurePlayerData(P)

    PickSpawnIndex(P:player):?int=
        var Lowest : int = -1
        var Candidates : []int = array{}
        for (Index -> Spawner : PlayerSpawners):
            T := Spawner.GetTransform()
            Usable := IsUsableRespawnTransform(T)
            if (Usable?):
                var Count : int = 0
                if (AvoidOccupiedPillars = true):
                    set Count = CountPlayersOnPosition(T.Translation, option{P})
                if (Lowest < 0 or Count < Lowest):
                    set Lowest = Count
                    set Candidates = array{Index}
                else if (Count = Lowest):
                    set Candidates = Candidates + array{Index}

        if (Candidates.Length > 0, Picked := Candidates[GetRandomInt(0, Candidates.Length - 1)]):
            return option{Picked}
        return false

    CountPlayersOnPosition(Center:vector3, MaybeIgnore:?player):int=
        Radius := OccupiedRadiusSafe()
        RadiusSquared := Radius * Radius
        var Count : int = 0
        var Present : []player = array{}

        for (Other -> _OtherData : PlayerData):
            Ignored := IsIgnoredPlayer(Other, MaybeIgnore)
            if (Ignored = false, OtherChar := Other.GetFortCharacter[], OtherChar.IsActive[]):
                InBand := IsInPillarBand(OtherChar.GetTransform().Translation, Center, RadiusSquared)
                if (InBand?):
                    set Count = Count + 1
                    set Present = Present + array{Other}

        if (Claims := PillarSpawnClaims[GetSession()]):
            Now := GetSimulationElapsedTime()
            for (Claim : Claims):
                ClaimIgnored := IsIgnoredPlayer(Claim.Claimant, MaybeIgnore)
                AlreadyHere := IsPlayerInList(Claim.Claimant, Present)
                if (ClaimIgnored = false, AlreadyHere = false, Claim.ExpiresAt > Now):
                    InBand := IsInPillarBand(Claim.Position, Center, RadiusSquared)
                    if (InBand?):
                        set Count = Count + 1

        if (Dummies := PillarTestDummies[GetSession()]):
            for (DummyPos : Dummies):
                InBand := IsInPillarBand(DummyPos, Center, RadiusSquared)
                if (InBand?):
                    set Count = Count + 1
        return Count

    IsInPillarBand(Pos:vector3, Center:vector3, RadiusSquared:float)<transacts>:logic=
        DX := Pos.X - Center.X
        DY := Pos.Y - Center.Y
        DZ := Pos.Z - Center.Z
        FlatDistSq := DX * DX + DY * DY
        if (FlatDistSq <= RadiusSquared, DZ >= -400.0, DZ <= 1500.0):
            return true
        return false

    IsIgnoredPlayer(Candidate:player, MaybeIgnore:?player):logic=
        if (Ignore := MaybeIgnore?, Candidate = Ignore):
            return true
        return false

    IsPlayerInList(Candidate:player, List:[]player):logic=
        for (Item : List):
            if (Item = Candidate):
                return true
        return false

    OccupiedRadiusSafe()<transacts>:float=
        if (PillarOccupiedRadius > 0.0):
            return PillarOccupiedRadius
        return 600.0

    ClaimSpawnPosition(P:player, Spot:vector3):void=
        Now := GetSimulationElapsedTime()
        var Kept : []pillar_spawn_claim = array{}
        if (Existing := PillarSpawnClaims[GetSession()]):
            for (Claim : Existing, Claim.ExpiresAt > Now, Claim.Claimant <> P):
                set Kept = Kept + array{Claim}
        NewClaim := pillar_spawn_claim:
            Claimant := P
            Position := Spot
            ExpiresAt := Now + PillarSpawnClaimSeconds
        if (set PillarSpawnClaims[GetSession()] = Kept + array{NewClaim}) {}

    CountPlayersOnSpawner(Index:int, P:player):int=
        if (Spawner := PlayerSpawners[Index]):
            return CountPlayersOnPosition(Spawner.GetTransform().Translation, option{P})
        return 0

    CountPlayersSharingWith(P:player):int=
        if (Char := P.GetFortCharacter[], Char.IsActive[]):
            return CountPlayersOnPosition(Char.GetTransform().Translation, option{P})
        return 0

    StartSpawnerGateLoop():void=
        if (AvoidOccupiedPillars = false or PlayerSpawners.Length <= 0):
            Debug("StartSpawnerGateLoop skipped | occupancy avoidance off or no spawners")
            return
        Debug("StartSpawnerGateLoop started | {PlayerSpawners.Length} spawners")
        Token := MatchStateToken
        spawn:
            SpawnerGateLoop(Token)

    SpawnerGateLoop(Token:int)<suspends>:void=
        var Applied : []int = array{}
        for (_Spawner : PlayerSpawners):
            set Applied = Applied + array{0}

        loop:
            # A new match can start while this loop sleeps. Only the current match owns the spawners.
            if (Token <> MatchStateToken or MatchRunning = false):
                Debug("SpawnerGateLoop stopped")
                return

            var Occupied : []logic = array{}
            var FreeCount : int = 0
            for (Spawner : PlayerSpawners):
                OnIt := CountPlayersOnPosition(Spawner.GetTransform().Translation, false)
                var Taken : logic = false
                if (OnIt > 0):
                    set Taken = true
                else:
                    set FreeCount = FreeCount + 1
                set Occupied = Occupied + array{Taken}

            for (Index -> Spawner : PlayerSpawners):
                var Want : int = 1
                if (FreeCount > 0, Taken := Occupied[Index], Taken = true):
                    set Want = 2
                if (Current := Applied[Index], Current <> Want):
                    if (Want = 1):
                        Spawner.Enable()
                    else:
                        Spawner.Disable()
                    if (set Applied[Index] = Want) {}

            Sleep(0.25)

    EnsurePlayerData(P:player):void=
        if (Existing := PlayerData[P]):
        else:
            Data := LuckyBlockPlayerData{}
            if (set PlayerData[P] = Data) {}

    RemovePlayerData(P:player):void=
        var NewMap : [player]LuckyBlockPlayerData = map{}
        for (Key -> Value : PlayerData, Key <> P):
            set NewMap = ConcatenateMaps(NewMap, map{Key => Value})
        set PlayerData = NewMap

        var NewSubscriptionMap : [player]logic = map{}
        for (Key -> Value : EliminationSubscribedByPlayer, Key <> P):
            set NewSubscriptionMap = ConcatenateMaps(NewSubscriptionMap, map{Key => Value})
        set EliminationSubscribedByPlayer = NewSubscriptionMap

    GetPlayerCount():int=
        var Count : int = 0
        for (P : GetPlayspace().GetPlayers()):
            set Count = Count + 1
        return Count

    GetAliveCount():int=
        var AliveCount : int = 0
        for (P -> Data : PlayerData):
            if (Data.Eliminated = false):
                set AliveCount = AliveCount + 1
        return AliveCount

    GetKillCount(P:player):int=
        return EconomyManager.GetEliminationCount(P)

    UpdatePlayersLeftHud():void=
        AliveCount := GetAliveCount()
        PlayersLeftHud.SetText(LBStringMessage("{AliveCount}"))
        PlayersLeftHud.Show()

    OnPlayerFell(FellAgent:agent):void=
        if (P := player[FellAgent]):
            EliminatePlayer(P)

    EliminatePlayer(P:player):void=
        if (Char := P.GetFortCharacter[]):
            Char.Damage(5000.0)

    SubscribePlayerEliminationIfNeeded(P:player):void=
        var AlreadySubscribed : logic = false
        if (Subscribed := EliminationSubscribedByPlayer[P]):
            set AlreadySubscribed = Subscribed

        if (AlreadySubscribed = true):
            return

        if (Char := P.GetFortCharacter[]):
            Char.EliminatedEvent().Subscribe(OnPlayerEliminated)
            if (set EliminationSubscribedByPlayer[P] = true) {}

    OnPlayerEliminated(Result:elimination_result):void=
        if (EliminatedAgent := Result.EliminatedCharacter.GetAgent[]):
            if (EliminatedPlayer := player[EliminatedAgent]):
                MarkPlayerEliminated(EliminatedPlayer)

    MarkPlayerEliminated(P:player):void=
        ClearEliminationSubscription(P)
        UpdatePlayersLeftHud()
        if (InstantRespawn = true):
            spawn:
                RespawnNow(P)

    RespawnNow(P:player)<suspends>:void=
        Sleep(InstantRespawnDelaySafe())
        TookTurn := AwaitRespawnTurn(P)
        if (TookTurn = false):
            return
        RespawnOnPickedPillar(P, 0)
        EnsureRespawned(P)

    AwaitRespawnTurn(P:player)<suspends>:logic=
        var Waited : logic = false
        loop:
            if (not P.IsActive[]):
                return false
            if (Waited = true, Char := P.GetFortCharacter[], Char.IsActive[]):
                return false
            Taken := IsRespawnTurnTaken()
            if (Taken = false):
                if (set RespawnTurnTaken[GetSession()] = true) {}
                spawn:
                    ReleaseRespawnTurnNextTick()
                return true
            set Waited = true
            Sleep(0.0)

    IsRespawnTurnTaken()<transacts>:logic=
        if (Taken := RespawnTurnTaken[GetSession()]):
            return Taken
        return false

    ReleaseRespawnTurnNextTick()<suspends>:void=
        Sleep(0.0)
        if (set RespawnTurnTaken[GetSession()] = false) {}

    EnsureRespawned(P:player)<suspends>:void=
        var Attempt : int = 0
        loop:
            Sleep(0.5)
            if (not P.IsActive[]):
                return
            if (Char := P.GetFortCharacter[], Char.IsActive[]):
                return
            set Attempt = Attempt + 1
            if (Attempt > 5):
                Debug("*** RESPAWN FAILED 5 TIMES *** leaving it to Fortnite's own respawn")
                return
            TookTurn := AwaitRespawnTurn(P)
            if (TookTurn = false):
                return
            RespawnOnPickedPillar(P, Attempt)

    RespawnOnPickedPillar(P:player, Attempt:int):void=
        MaybeIndex := PickSpawnIndex(P)
        if (Index := MaybeIndex?, Spawner := PlayerSpawners[Index]):
            T := Spawner.GetTransform()
            var Lift : float = PillarSpawnLiftCm
            var NudgeX : float = 0.0
            var NudgeY : float = 0.0
            if (Attempt > 0):
                set Lift = 250.0
                Angle := GetRandomFloat(0.0, 2.0 * PiFloat)
                Dist := GetRandomFloat(0.0, PillarRetryNudgeCm)
                set NudgeX = Dist * Cos(Angle)
                set NudgeY = Dist * Sin(Angle)
            Pos := vector3:
                X := T.Translation.X + NudgeX
                Y := T.Translation.Y + NudgeY
                Z := T.Translation.Z + Lift
            ClaimSpawnPosition(P, T.Translation)
            P.Respawn(Pos, FacingMapCentre(Pos, T.Rotation))
            if (Attempt > 0):
                Debug("Respawn did not take | retry {Attempt} at spawner {Index}")
        else:
            Debug("*** No player spawner with a usable transform *** leaving the respawn to Fortnite's own flow.")

    FacingMapCentre(Pos:vector3, Fallback:rotation):rotation=
        var SumX : float = 0.0
        var SumY : float = 0.0
        var Count : int = 0
        for (Spawner : PlayerSpawners):
            T := Spawner.GetTransform()
            Usable := IsUsableRespawnTransform(T)
            if (Usable?):
                set SumX = SumX + T.Translation.X
                set SumY = SumY + T.Translation.Y
                set Count = Count + 1
        if (Count <= 0):
            return Fallback

        DX := SumX / (Count * 1.0) - Pos.X
        DY := SumY / (Count * 1.0) - Pos.Y
        YawDegrees := ArcTan(DY, DX) * 180.0 / PiFloat

        var Yaw : float = YawDegrees
        if (Steps := Round[YawDegrees / 45.0]):
            set Yaw = Steps * 45.0
        return MakeRotationFromYawPitchRollDegrees(Yaw, 0.0, 0.0)

    IsUsableRespawnTransform(T:transform):logic=
        Pos := T.Translation
        if (Pos.X > -1.0, Pos.X < 1.0, Pos.Y > -1.0, Pos.Y < 1.0, Pos.Z > -1.0, Pos.Z < 1.0):
            return false
        return true

    InstantRespawnDelaySafe()<transacts>:float=
        if (InstantRespawnDelaySeconds >= 0.0):
            return InstantRespawnDelaySeconds
        return 0.0

    ClearEliminationSubscription(P:player):void=
        var Remaining : [player]logic = map{}
        for (Key -> Value : EliminationSubscribedByPlayer, Key <> P):
            set Remaining = ConcatenateMaps(Remaining, map{Key => Value})
        set EliminationSubscribedByPlayer = Remaining

    GrantKillRewards(Eliminator:player):void=
        if (Data := PlayerData[Eliminator]):
            set Data.Kills = Data.Kills + 1
        Persistence.AddKill(Eliminator)
        EconomyManager.GrantKillGold(Eliminator)
        EconomyManager.AddElimination(Eliminator)

    DisableAllPillarBarriers():void=
        Debug("DisableAllPillarBarriers | count={PillarBarriers.Length}")
        for (Barrier : PillarBarriers):
            Barrier.Disable()

    StartPeriodicGrantLoop():void=
        if (PeriodicGrantEverySeconds <= 0):
            Debug("StartPeriodicGrantLoop aborted because PeriodicGrantEverySeconds <= 0")
            return

        Debug("StartPeriodicGrantLoop started")
        Token := MatchStateToken
        spawn:
            PeriodicGrantLoop(Token)

    PeriodicGrantLoop(Token:int)<suspends>:void=
        var SecondsLeft : int = PeriodicGrantIntervalSeconds()
        loop:
            if (Token <> MatchStateToken or MatchRunning = false):
                HideGrantTimer()
                Debug("PeriodicGrantLoop stopped")
                return

            ShowGrantTimer(SecondsLeft)
            Sleep(1.0)

            if (Token <> MatchStateToken or MatchRunning = false):
                HideGrantTimer()
                Debug("PeriodicGrantLoop stopped after sleep")
                return

            set SecondsLeft = SecondsLeft - 1
            if (SecondsLeft <= 0):
                spawn:
                    GrantPeriodicItems()
                set SecondsLeft = PeriodicGrantIntervalSeconds()

    PeriodicGrantIntervalSeconds()<transacts>:int=
        if (PeriodicGrantEverySeconds > 0):
            return PeriodicGrantEverySeconds
        return 5

    GrantPeriodicItems()<suspends>:void=
        AllPlayers := GetPlayspace().GetPlayers()
        Debug("GrantPeriodicItems firing for {AllPlayers.Length} player(s)")
        for (Index -> P : AllPlayers):
            if (Index > 0, Mod[Index, PeriodicGrantsPerTick] = 0):
                Sleep(0.0)
            if (P.IsActive[]):
                if (Mix := PeriodicGrantMix[GetSession()]):
                    Mix.GrantTo(P)
                else:
                    PeriodicItemGranter.CycleToRandomItem(P)
                    if (PeriodicGranterUsesGrantOnCycle = false):
                        PeriodicItemGranter.GrantItem(P)

    ShowGrantTimer(SecondsLeft:int):void=
        for (P : GetPlayspace().GetPlayers()):
            ShowGrantTimerFor(P, SecondsLeft)

    ShowGrantTimerFor(P:player, SecondsLeft:int):void=
        if (Display := NextItemDisplay?):
            Display.ShowNextItemTimer(P, SecondsLeft)
            return

        if (not GrantTimerUIByPlayer[P]):
            NewUI := MakeGrantTimerUI()
            if (set GrantTimerUIByPlayer[P] = NewUI) {}

        if (UI := GrantTimerUIByPlayer[P]):
            UI.Label.SetText(StringMessage("{SecondsLeft}"))
            if (UI.Shown = false, PlayerUI := GetPlayerUI[P]):
                PlayerUI.AddWidget(UI.Root, player_ui_slot:
                    ZOrder := 12
                    InputMode := ui_input_mode.None
                )
                set UI.Shown = true

    HideGrantTimer():void=
        if (Display := NextItemDisplay?):
            Display.HideNextItemTimerForAll()
            return
        HideLegacyGrantTimer()

    HideLegacyGrantTimer():void=
        for (P -> UI : GrantTimerUIByPlayer):
            if (UI.Shown = true, PlayerUI := GetPlayerUI[P]):
                PlayerUI.RemoveWidget(UI.Root)
            set UI.Shown = false

    RemoveGrantTimerFor(P:player):void=
        if (Display := NextItemDisplay?):
            Display.RemoveNextItemPlayer(P)

        var Remaining : [player]grant_timer_ui = map{}
        for (Key -> Value : GrantTimerUIByPlayer, Key <> P):
            set Remaining = ConcatenateMaps(Remaining, map{Key => Value})
        set GrantTimerUIByPlayer = Remaining

    StartPeriodicMaterialLoop():void=
        if (MaterialGrantEverySeconds <= 0):
            Debug("StartPeriodicMaterialLoop aborted because MaterialGrantEverySeconds <= 0")
            return

        Debug("StartPeriodicMaterialLoop started | every {MaterialGrantEverySeconds}s")
        Token := MatchStateToken
        spawn:
            PeriodicMaterialLoop(Token)

    PeriodicMaterialLoop(Token:int)<suspends>:void=
        loop:
            if (Token <> MatchStateToken or MatchRunning = false):
                Debug("PeriodicMaterialLoop stopped")
                return

            Sleep(MaterialGrantIntervalSeconds() * 1.0)

            if (Token <> MatchStateToken or MatchRunning = false):
                Debug("PeriodicMaterialLoop stopped after sleep")
                return

            GrantPeriodicMaterials()

    MaterialGrantIntervalSeconds()<transacts>:int=
        if (MaterialGrantEverySeconds > 0):
            return MaterialGrantEverySeconds
        return 30

    GrantPeriodicMaterials():void=
        AllPlayers := GetPlayspace().GetPlayers()
        Debug("GrantPeriodicMaterials firing for {AllPlayers.Length} player(s)")
        for (P : AllPlayers):
            MaterialItemGranter.CycleToRandomItem(P)
            if (MaterialGranterUsesGrantOnCycle = false):
                MaterialItemGranter.GrantItem(P)

    StartAirdropLoop():void=
        if (AirdropEverySeconds <= 0):
            Debug("StartAirdropLoop aborted because AirdropEverySeconds <= 0")
            return

        Debug("StartAirdropLoop started | every {AirdropEverySeconds}s")
        Token := MatchStateToken
        spawn:
            AirdropLoop(Token)

    AirdropLoop(Token:int)<suspends>:void=
        loop:
            if (Token <> MatchStateToken or MatchRunning = false):
                Debug("AirdropLoop stopped")
                return

            Sleep(AirdropIntervalSeconds() * 1.0)

            if (Token <> MatchStateToken or MatchRunning = false):
                Debug("AirdropLoop stopped after sleep")
                return

            DropAirdrop()

    AirdropIntervalSeconds()<transacts>:int=
        if (AirdropEverySeconds > 0):
            return AirdropEverySeconds
        return 120

    DropAirdrop():void=
        if (AirdropReplacePrevious = true):
            AirdropSpawner.DestroySpawnedDrops()
        AirdropSpawner.Spawn()
        Debug("Airdrop spawned")

    StartRandomPropLoop():void=
        if (RandomPropSpawnEverySeconds <= 0.0):
            Debug("StartRandomPropLoop aborted because RandomPropSpawnEverySeconds <= 0")
            return
        if (RandomProps.Length <= 0):
            Debug("StartRandomPropLoop aborted because RandomProps is empty")
            return
        if (PillarList.Length <= 0):
            Debug("StartRandomPropLoop aborted because PillarList is empty")
            return

        Debug("StartRandomPropLoop started")
        Token := MatchStateToken
        SpawnRandomPropsForAllAnchors()
        spawn:
            RandomPropLoop(Token)

    RandomPropLoop(Token:int)<suspends>:void=
        loop:
            if (Token <> MatchStateToken or MatchRunning = false):
                Debug("RandomPropLoop stopped")
                return

            Sleep(RandomPropSpawnEverySeconds)

            if (Token <> MatchStateToken or MatchRunning = false):
                Debug("RandomPropLoop stopped after sleep")
                return

            SpawnRandomPropsForAllAnchors()

    SpawnRandomPropsForAllAnchors():void=
        for (AnchorIndex -> Pillar : PillarList):
            SpawnRandomPropForPillar(AnchorIndex, Pillar)

    SpawnRandomPropForPillar(AnchorIndex:int, Pillar:lucky_block_pillar):void=
        DisposeSpawnedRandomPropForAnchor(AnchorIndex)

        PropCount := RandomProps.Length
        if (PropCount <= 0):
            return

        OffsetCount := 8
        var OffsetIndex : int = AnchorIndex
        loop:
            if (OffsetIndex < OffsetCount):
                break
            set OffsetIndex = OffsetIndex - OffsetCount

        if (ChosenAsset := RandomProps[GetRandomInt(0, PropCount - 1)]):
            AnchorTransform := Pillar.PillarCosmeticAnchorProp.GetTransform()
            BaseOffset := GetSymmetricSpawnOffsetByIndex(OffsetIndex)

            SpawnTranslation := vector3{
                X := AnchorTransform.Translation.X + BaseOffset.X,
                Y := AnchorTransform.Translation.Y + BaseOffset.Y,
                Z := 6144.0
            }

            SpawnTransform := transform{
                Translation := SpawnTranslation,
                Rotation := AnchorTransform.Rotation,
                Scale := AnchorTransform.Scale
            }

            SpawnResult := SpawnProp(ChosenAsset, SpawnTransform)
            if (SpawnedProp := SpawnResult(0)?):
                if (set SpawnedRandomPropByAnchorIndex[AnchorIndex] = SpawnedProp) {}
            else:
                Debug("SpawnRandomPropForPillar failed for AnchorIndex={AnchorIndex}")

    DisposeSpawnedRandomPropForAnchor(AnchorIndex:int):void=
        if (ExistingProp := SpawnedRandomPropByAnchorIndex[AnchorIndex]):
            ExistingProp.Dispose()

        var NewMap : [int]creative_prop = map{}
        for (Key -> Value : SpawnedRandomPropByAnchorIndex, Key <> AnchorIndex):
            set NewMap = ConcatenateMaps(NewMap, map{Key => Value})
        set SpawnedRandomPropByAnchorIndex = NewMap

    GetSymmetricSpawnOffsetByIndex(Index:int):vector3=
        if (Index = 0):
            return vector3{X := -192.0, Y :=  192.0, Z := 128.0}
        if (Index = 1):
            return vector3{X :=    0.0, Y :=  192.0, Z := 128.0}
        if (Index = 2):
            return vector3{X :=  192.0, Y :=  192.0, Z := 128.0}
        if (Index = 3):
            return vector3{X :=  192.0, Y :=    0.0, Z := 128.0}
        if (Index = 4):
            return vector3{X :=  192.0, Y := -192.0, Z := 128.0}
        if (Index = 5):
            return vector3{X :=    0.0, Y := -192.0, Z := 128.0}
        if (Index = 6):
            return vector3{X := -192.0, Y := -192.0, Z := 128.0}
        return vector3{X := -192.0, Y :=    0.0, Z := 128.0}
