using { /Verse.org/SceneGraph }
using { /Verse.org/Assets }
using { /UnrealEngine.com/Assets }
using { /Fortnite.com/Game }
using { /Fortnite.com/Playspaces }
using { WBP.DropChar }
using. TextMaterialNeww.text_display_manager
using { /Verse.org }
using { Entities }
using { GameCharacters }
using { Scripts.Manager.Hotbar }
using { Scripts.GameCharacters.Collections }
using { Scripts.GameCharacters.Instances }
using { Persistence }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /Fortnite.com/Devices }
using { /Verse.org/SpatialMath }
using { /UnrealEngine.com/Temporary/SpatialMath }
using { AgentManager }
using { Scripts.AgentManager.AgentUtility }
using { /Fortnite.com/Characters }
using { /UnrealEngine.com/Temporary/UI }
using { Meshes }
using { Helper }
using { /Verse.org/Colors }

using { EventManager }
using { Manager }
using { NPC }

using { Components }
using { Entities }
using. Textures
using { /Fortnite.com/Marketplace }
using. Manager.EntitlementFolder

cleanup_entry<public> := class():
    Entity<public> : entity
    IsCharacter<public> : logic

grid_cell<public> := class():
    var IsOccupied<public> : logic = false
    var Occupant<public> : ?entity = false
    CellIndex<public> : int = -1
    WorldPosition<public> : (/Verse.org/SpatialMath:)vector3 = (/Verse.org/SpatialMath:)vector3{}

pending_spawn_entry<public> := class():
    Character<public> : each_character
    Collection<public> : each_collection
    SpawnPointEntity<public> : entity
    SimEntity<public> : entity
    Volume<public> : custom_volume
    TimeLeft<public> : float = 60.0
    Level<public> : int = -1
    GridCellIndex<public> : int = -1
    Traits<public> : []etrait = array{}

var CharacterMap<public> : weak_map(session, [character_rarity]each_character_rarity) = map{}
var CollectionArray<public> : weak_map(session, []each_collection) = map{}
var EventCollectionOverride<public> : weak_map(session, ecollection2) = map{}

GetEventCollectionOverride<public>()<transacts>:ecollection2 =
    if (C := EventCollectionOverride[GetSession()]) then C else ecollection2.Default
var PendingCleanUp<public> : weak_map(session, []cleanup_entry) = map{}
var CleanupReadIndex<public> : weak_map(session, int) = map{}
var PendingSpawns<public> : weak_map(session, []pending_spawn_entry) = map{}
var SpawnReadIndex<public> : weak_map(session, int) = map{}
var VolumeMap<public> : weak_map(session, [int]custom_volume) = map{}
var NPCVolumeMap<public> : weak_map(session, [agent]custom_volume) = map{}
var SharedChaseVolume<public> : weak_map(session, volume_device) = map{}
var SharedJailProp<public> : weak_map(session, creative_prop_asset) = map{}

var RefreshLoopGen<public> : weak_map(session, int) = map{}
var GoatTimerGen<public> : weak_map(session, int) = map{}

GetSharedChaseVolume<public>()<transacts><decides> : volume_device =
    return SharedChaseVolume[GetSession()]
var NextInstanceID<public> : weak_map(session, int) = map{}

TotalBaseComponents<public> : int = 5
var ReadyBaseComponents<public> : weak_map(session, int) = map{}
var IsAllBasesReady<public> : weak_map(session, logic) = map{}

GetReadyState<public>()<transacts>:logic=
    if (Existing := IsAllBasesReady[GetSession()]):
        return Existing
    else:
        New := false
        if (set IsAllBasesReady[GetSession()] = New):
        return New

GetPendingCleanUp<public>()<transacts>:[]cleanup_entry=
    if (Existing := PendingCleanUp[GetSession()]):
        return Existing
    else:
        New := array{}
        if (set PendingCleanUp[GetSession()] = New):
        return New

GetPendingSpawns<public>()<transacts>:[]pending_spawn_entry=
    if (Existing := PendingSpawns[GetSession()]):
        return Existing
    else:
        New : []pending_spawn_entry = array{}
        if (set PendingSpawns[GetSession()] = New):
        return New

GetSpawnBacklog<public>()<transacts>:int =
    var Read : int = 0
    if (R := SpawnReadIndex[GetSession()]):
        set Read = R
    Backlog := GetPendingSpawns().Length - Read
    if (Backlog > 0) then Backlog else 0

GetCleanupBacklog<public>()<transacts>:int =
    var Read : int = 0
    if (R := CleanupReadIndex[GetSession()]):
        set Read = R
    Backlog := GetPendingCleanUp().Length - Read
    if (Backlog > 0) then Backlog else 0

QueueSpawn(Character : each_character, Collection : each_collection, SpawnPointEntity : entity, SimEntity : entity, Volume : custom_volume, TimeLeft : float, Level : int, GridCellIndex : int, ?Traits : []etrait = array{}):void =
    if. set PendingSpawns[GetSession()] += array{
        pending_spawn_entry{
            Character := Character
            Collection := Collection
            SpawnPointEntity := SpawnPointEntity
            SimEntity := SimEntity
            Volume := Volume
            TimeLeft := TimeLeft
            Level := Level
            GridCellIndex := GridCellIndex
            Traits := Traits
        }
    }

OnBaseReady<public>():void=
    var Current : int = 0
    if (Existing := ReadyBaseComponents[GetSession()]):
        set Current = Existing

    NewCount := Current + 1
    if (set ReadyBaseComponents[GetSession()] = NewCount):
    if (NewCount = TotalBaseComponents):
        if (set IsAllBasesReady[GetSession()] = true):
        GetEvent().AllBasesReadyEvent.Signal()

AwaitGameReady<public>()<suspends>:void=
    var Waited : float = 0.0
    loop:
        if (GetReadyState()?):
            return
        if (Waited >= 30.0):
            return
        Sleep(0.25)
        set Waited += 0.25

guaranteed_spawn_entry<public> := class():
    CharacterName<public> : ?string = false
    Collection<public> : ?ecollection2 = false
    Rarity<public> : character_rarity = character_rarity.Common
    TimeLeft<public> : float = 60.0
    Level<public> : int = -1
    ZoneIndex<public> : int = -1
    Traits<public> : []etrait = array{}

ShowPrisonEntity<public>(E : entity):void =
    if (MeshComp := E.GetComponent[mesh_component]):
        MeshComp.Show()
    for (Descendant : E.FindDescendantComponents(mesh_component)):
        Descendant.Show()

HidePrisonEntity<public>(E : entity):void =
    if (MeshComp := E.GetComponent[mesh_component]):
        MeshComp.Hide()
    for (Descendant : E.FindDescendantComponents(mesh_component)):
        Descendant.Hide()

GetPrisonMaterialForCollection<public>(Col : ecollection2)<transacts>:material =
    case (Col):
        ecollection2.Gold    => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_ColorTexture1{}
        ecollection2.Diamond => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_ColorTexture4{}
        ecollection2.Rainbow => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_Rainbow{}
        ecollection2.Tokyo  => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_TokyoJail{}
        ecollection2.Redmoon    => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_RedmoonJail{}
        ecollection2.BlackWhite  => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_ColorTextureBlackWight1{}
        ecollection2.Lava    => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_RedmoonJail{}
        _                   => Capo.AllCharacters.NewBack.Brainrot_Megapack._MATERIALS.MI_Base{}

SetPrisonMeshSlot<public>(MeshComp : mesh_component, Mat : material):void =
    if (M := Capo.Models.PrisonAbdul[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.PrisonAbdul_with_col.StaticMeshes.PrisonAbdul_with_col[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.Base1[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.Base2[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.Bill[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.Floor[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.Stand_014[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.Stand_015[MeshComp]):
        set M.Atlas_Color_chart_png = Mat
    else if (M := Capo.Models.Stand_017[MeshComp]):
        set M.Atlas_Color_chart_png = Mat

SetPrisonMaterial<public>(E : entity, Mat : material):void =
    if (MeshComp := E.GetComponent[mesh_component]):
        SetPrisonMeshSlot(MeshComp, Mat)
    for (Descendant : E.FindDescendantComponents(mesh_component)):
        SetPrisonMeshSlot(Descendant, Mat)

RollZoneCollection<public>()<transacts>:ecollection2 =
    Roll := GetRandomFloat(0.0, 100.0)
    if (Roll < 95.0):
        return ecollection2.Default
    if (Roll < 98.75):
        return ecollection2.Gold
    if (Roll < 99.75):
        return ecollection2.Diamond
    ecollection2.Rainbow

RollZoneCollectionDuringEvent<public>(EventCol : ecollection2)<transacts>:ecollection2 =
    if (GetRandomFloat(0.0, 100.0) < 50.0):
        return EventCol
    RollZoneCollection()

ZoneCollectionRefreshLoop()<suspends>:void =
    RefreshInterval : float = 300.0
    Sleep(0.0)
    var MyGen : int = 1
    if (Cur := RefreshLoopGen[GetSession()]):
        set MyGen = Cur + 1
    if (set RefreshLoopGen[GetSession()] = MyGen) {}
    var SecondsLeft : float = RefreshInterval
    if (Volumes := VolumeMap[GetSession()]):
        for (ZoneIdx -> Vol : Volumes):
            Vol.ApplyCollectionState(ecollection2.Default)
            if (Sim := Vol.SimEntity?):
                Vol.SpawnRefreshTimerText(Sim, SecondsLeft)
    loop:
        Sleep(1.0)
        if (Cur := RefreshLoopGen[GetSession()], Cur <> MyGen):
            return
        set SecondsLeft -= 1.0
        if (Volumes := VolumeMap[GetSession()]):
            if (SecondsLeft <= 0.0):
                OverrideCol := GetEventCollectionOverride()
                for (ZoneIdx -> Vol : Volumes):
                    OldCol := Vol.CurrentCollection
                    NewCol := if (OverrideCol <> ecollection2.Default) then RollZoneCollectionDuringEvent(OverrideCol) else RollZoneCollection()
                    set Vol.CurrentCollection = NewCol
                    Vol.ApplyCollectionState(NewCol)
                    if (NewCol <> OldCol):
                        spawn{Vol.PlayRefreshVFX()}
                        ClampZoneWallsToMax(ZoneIdx)
                set SecondsLeft = RefreshInterval
            PlayerPositions :=
                if (FirstVol := Volumes[0], Sim := FirstVol.SimEntity?, Playspace := Sim.GetPlayspaceForEntity[]):
                    for (P : Playspace.GetPlayers(), FC := P.GetFortCharacter[]):
                        FromTransform(FC.GetTransform()).Translation
                else:
                    array{}
            for (ZoneIdx -> Vol : Volumes):
                var IsPrisonVisible : logic = false
                PrisonPos := Vol.PrisonDefault.GetGlobalTransform().Translation
                for (PPos : PlayerPositions):
                    if ((/Verse.org/SpatialMath:)Distance(PPos, PrisonPos) <= Vol.ZoneRefreshViewDistance):
                        set IsPrisonVisible = true
                Vol.SetRefreshTextVisible(IsPrisonVisible)
                if (IsPrisonVisible?):
                    Vol.UpdateRefreshTimerText(SecondsLeft)

ForceAllZonesCollection(Col : ecollection2, ClampDown : logic):void =
    if (Volumes := VolumeMap[GetSession()]):
        for (ZoneIdx -> Vol : Volumes):
            OldCol := Vol.CurrentCollection
            set Vol.CurrentCollection = Col
            Vol.ApplyCollectionState(Col)
            if (Col <> OldCol):
                spawn{ Vol.PlayRefreshVFX() }
                if (ClampDown?):
                    ClampZoneWallsToMax(ZoneIdx)

RollAllZonesForEvent(EventCol : ecollection2):void =
    if (Volumes := VolumeMap[GetSession()]):
        for (ZoneIdx -> Vol : Volumes):
            OldCol := Vol.CurrentCollection
            NewCol := RollZoneCollectionDuringEvent(EventCol)
            set Vol.CurrentCollection = NewCol
            Vol.ApplyCollectionState(NewCol)
            if (NewCol <> OldCol):
                spawn{ Vol.PlayRefreshVFX() }
                ClampZoneWallsToMax(ZoneIdx)

SetEventCollectionOverride<public>(Col : ecollection2):void =
    if (set EventCollectionOverride[GetSession()] = Col) {}
    RollAllZonesForEvent(Col)

ClearEventCollectionOverride<public>():void =
    if (set EventCollectionOverride[GetSession()] = ecollection2.Default) {}
    ForceAllZonesCollection(ecollection2.Default, true)

zone_weights<public> := struct:
    Common : float = 0.0
    Rare : float = 0.0
    Epic : float = 0.0
    Legendary : float = 0.0
    Mythic : float = 0.0
    Cosmic : float = 0.0
    Secret : float = 0.0
    Celestial : float = 0.0
    OG : float = 0.0
    Goat : float = 0.0

GetNormalWeightsForZone<public>(ZoneIndex : int)<transacts>:?zone_weights =
    case (ZoneIndex):
        0  => option{zone_weights{Common := 100.0}}
        1  => option{zone_weights{Common := 100.0}}
        2  => option{zone_weights{Rare := 100.0}}
        3  => option{zone_weights{Rare := 100.0}}
        4  => option{zone_weights{Epic := 100.0}}
        5  => option{zone_weights{Epic := 100.0}}
        6  => option{zone_weights{Legendary := 100.0}}
        7  => option{zone_weights{Legendary := 100.0}}
        8  => option{zone_weights{Mythic := 100.0}}
        9  => option{zone_weights{Mythic := 100.0}}
        10 => option{zone_weights{Cosmic := 100.0}}
        11 => option{zone_weights{Cosmic := 100.0}}
        12 => option{zone_weights{Secret := 100.0}}
        13 => option{zone_weights{Secret := 100.0}}
        14 => option{zone_weights{Celestial := 100.0}}
        15 => option{zone_weights{Celestial := 100.0}}
        16 => option{zone_weights{OG := 100.0}}
        17 => option{zone_weights{OG := 100.0}}
        _ => false

GetVIPWeightsForZone<public>(ZoneIndex : int)<transacts>:?zone_weights =
    case (ZoneIndex):
        0  => option{zone_weights{Rare := 100.0}}
        1  => option{zone_weights{Rare := 100.0}}
        2  => option{zone_weights{Epic := 100.0}}
        3  => option{zone_weights{Epic := 100.0}}
        4  => option{zone_weights{Legendary := 100.0}}
        5  => option{zone_weights{Legendary := 100.0}}
        6  => option{zone_weights{Mythic := 100.0}}
        7  => option{zone_weights{Mythic := 100.0}}
        8  => option{zone_weights{Cosmic := 100.0}}
        9  => option{zone_weights{Cosmic := 100.0}}
        10 => option{zone_weights{Secret := 100.0}}
        11 => option{zone_weights{Secret := 100.0}}
        12 => option{zone_weights{Celestial := 100.0}}
        13 => option{zone_weights{Celestial := 100.0}}
        14 => option{zone_weights{OG := 100.0}}
        15 => option{zone_weights{OG := 100.0}}
        16 => option{zone_weights{OG := 100.0}}
        17 => option{zone_weights{OG := 100.0}}
        _ => false

IsBetterZoneInSubarea<public>(ZoneIndex : int)<transacts>:logic =
    if (Mod[ZoneIndex, 2] = 1) then true else false

PickFromZoneWeights<public>(W : zone_weights)<transacts>:?character_rarity =
    TotalWeight := W.Common + W.Rare + W.Epic + W.Legendary + W.Mythic + W.Cosmic + W.Secret + W.Celestial + W.OG + W.Goat
    if (TotalWeight <= 0.0):
        return false
    RandomValue := GetRandomFloat(0.0, TotalWeight)
    var Accumulated : float = 0.0
    set Accumulated += W.Common
    if (RandomValue <= Accumulated and W.Common > 0.0):
        return option{character_rarity.Common}
    set Accumulated += W.Rare
    if (RandomValue <= Accumulated and W.Rare > 0.0):
        return option{character_rarity.Rare}
    set Accumulated += W.Epic
    if (RandomValue <= Accumulated and W.Epic > 0.0):
        return option{character_rarity.Epic}
    set Accumulated += W.Legendary
    if (RandomValue <= Accumulated and W.Legendary > 0.0):
        return option{character_rarity.Legendary}
    set Accumulated += W.Mythic
    if (RandomValue <= Accumulated and W.Mythic > 0.0):
        return option{character_rarity.Mythic}
    set Accumulated += W.Cosmic
    if (RandomValue <= Accumulated and W.Cosmic > 0.0):
        return option{character_rarity.Cosmic}
    set Accumulated += W.Secret
    if (RandomValue <= Accumulated and W.Secret > 0.0):
        return option{character_rarity.Secret}
    set Accumulated += W.Celestial
    if (RandomValue <= Accumulated and W.Celestial > 0.0):
        return option{character_rarity.Celestial}
    set Accumulated += W.OG
    if (RandomValue <= Accumulated and W.OG > 0.0):
        return option{character_rarity.OG}
    if (W.Goat > 0.0):
        return option{character_rarity.Goat}
    false

NPCSpawnLeaseSeconds : float = 5.0

custom_volume<public> := class():
    var Index<public> : int = -1

    @editable SpawnPoints<public> : []entity = array{}
    @editable VolumeDevice<public> : volume_device = volume_device{}
    @editable NPCSpawner<public> : npc_spawner_device = npc_spawner_device{}
    @editable NPCSpawnAudio<public> : audio_player_device = audio_player_device{}
    @editable NPCChaseSpeed<public> : float = 1.0
    @editable AttackModulator<public> : movement_modulator_device = movement_modulator_device{}
    @editable HitAnimation<public> : ?animation_sequence = false

    var SpawnLeaseUntil<public> : float = 0.0
    @editable RespawnInterval<public> : float = 60.0

    @editable TextViewDistance<public> : float = 3000.0

    @editable ZoneRefreshViewDistance<public> : float = 7500.0

    @editable VIPSpawnSlotIndices<public> : []int = array{}

    @editable PrisonDefault<public> : entity = entity{}

    var CurrentCollection<public> : ecollection2 = ecollection2.Default

    var TimerTextEntity<public> : ?entity = false
    var LabelTextEntity<public> : ?entity = false
    var LastTimerText<public> : string = ""
    var TimerHandle<internal> : ?text_display_handle = false
    var RefreshLabelHandle<internal> : ?text_display_handle = false
    var TextMgr<internal> : text_display_manager_device = text_display_manager_device{}
    var RefreshTextHidden<public> : logic = false

    IsVIPSpawnSlot<public>(Idx : int)<transacts>:logic =
        var Found : logic = false
        for (VIPIdx : VIPSpawnSlotIndices):
            if (VIPIdx = Idx):
                set Found = true
        Found

    var GuaranteedSlots<public> : [int]logic = map{}

    SlotGuaranteed<public>(Idx : int)<transacts>:logic =
        if (V := GuaranteedSlots[Idx], V?):
            true
        else:
            false

    MarkGuaranteed<public>(Idx : int):void =
        if (set GuaranteedSlots[Idx] = true) {}

    ReleaseGuaranteed<public>(Idx : int):void =
        if (set GuaranteedSlots[Idx] = false) {}

    ApplyCollectionState<public>(Col : ecollection2):void =
        SetPrisonMaterial(PrisonDefault, GetPrisonMaterialForCollection(Col))
        if (H := RefreshLabelHandle?):
            LabelColor := ToCollectionTextColor(Col)
            TextMgr.Update(H, text_display_update{Text := option{map{0 => "{ToString(Col)}:"}}, Style := option{DisplayMaterialSettings{TextSettings := TextMaterialSettings{RowsSettings := map{0 => RowMaterialSettings{TextColor1 := option{LabelColor}, TextColor2 := option{LabelColor}}}}}}})

    GetZoneEffectiveCollection<public>()<transacts>:?each_collection =
        if (CurrentCollection <> ecollection2.Default):
            for (C : GetCollectionArray(), C.Collection = CurrentCollection):
                return option{C}
        GetRandomCollection()

    SpawnRefreshTimerText<public>(Sim : entity, SecondsLeft : float):void =
        if (Old := TimerTextEntity?):
            if (H := TimerHandle?):
                TextMgr.Release(H)
            set TimerHandle = false
            Old.RemoveFromParent()
            set TimerTextEntity = false
        if (OldLabel := LabelTextEntity?):
            if (H := RefreshLabelHandle?):
                TextMgr.Release(H)
            set RefreshLabelHandle = false
            OldLabel.RemoveFromParent()
            set LabelTextEntity = false
        set LastTimerText = ""
        set RefreshTextHidden = false

        var BaseXform : (/Verse.org/SpatialMath:)transform = PrisonDefault.GetGlobalTransform()
        set BaseXform.Translation.Up += 850.0

        var LabelXform : (/Verse.org/SpatialMath:)transform = BaseXform
        set LabelXform.Translation.Up += 220.0
        LabelEnt := entity{}
        LabelMesh := TextMaterialNeww.MakeText6RowMesh(LabelEnt)
        LabelEnt.AddComponents(array{LabelMesh})
        Sim.AddEntities(array{LabelEnt})
        LabelEnt.SetGlobalTransform(LabelXform)
        LabelColor := ToCollectionTextColor(CurrentCollection)
        LabelSettings := text_display_settings{
            Text := map{0 => "{ToString(CurrentCollection)}:"},
            UseEffects := false,
            Variant := text_display_variant.TextOnly,
            Rows := option{1},
            Fonts := option{map{0 => TextMaterialNeww.font_type.MontserratBold}},
            Style := DisplayMaterialSettings{
                EnableFaceCamera := option{true},
                TextSettings := TextMaterialSettings{
                    GlobalSettings := TextGlobalMaterialSettings{BaseHeight := option{50.0}},
                    RowsSettings := map{0 => RowMaterialSettings{Scale := option{2.75}, TextColor1 := option{LabelColor}, TextColor2 := option{LabelColor}}}
                }
            }
        }
        MaybeLabelH := TextMgr.RegisterSceneGraph(LabelMesh, LabelSettings, false, false)
        if (H := MaybeLabelH?):
            set RefreshLabelHandle = option{H}
        set LabelTextEntity = option{LabelEnt}

        InitialText := "[icon6]" + FormatGoatTimerText(SecondsLeft)
        TimerEnt := entity{}
        TimerMesh := TextMaterialNeww.MakeText6RowMesh(TimerEnt)
        TimerEnt.AddComponents(array{TimerMesh})
        Sim.AddEntities(array{TimerEnt})
        TimerEnt.SetGlobalTransform(BaseXform)
        TimerSettings := text_display_settings{
            Text := map{0 => InitialText},
            UseEffects := false,
            Variant := text_display_variant.TextOnly,
            Rows := option{1},
            Fonts := option{map{0 => TextMaterialNeww.font_type.MontserratBold}},
            Style := DisplayMaterialSettings{
                EnableFaceCamera := option{true},
                TextSettings := TextMaterialSettings{
                    GlobalSettings := TextGlobalMaterialSettings{BaseHeight := option{50.0}},
                    RowsSettings := map{0 => RowMaterialSettings{Scale := option{2.75}, TextColor1 := option{color{R := 1.0, G := 0.0, B := 0.0}}, TextColor2 := option{color{R := 1.0, G := 0.0, B := 0.0}}}}
                }
            }
        }
        MaybeTimerH := TextMgr.RegisterSceneGraph(TimerMesh, TimerSettings, false, false)
        if (H := MaybeTimerH?):
            set TimerHandle = option{H}
        set TimerTextEntity = option{TimerEnt}
        set LastTimerText = InitialText

    PlayRefreshVFX<public>()<suspends>:void =
        if (Sim := SimEntity?):
            Host := entity{}
            Sim.AddEntities(array{Host})
            Host.SetGlobalTransform(PrisonDefault.GetGlobalTransform())
            Particles := RAPHIVFXPACKULTIMATEMEGAPROFESSIONAL.vfx.RockBrokenVFX.P_Poofemerald1{Entity := Host}
            Host.AddComponents(array{Particles})
            Sleep(2.0)
            Host.RemoveFromParent()

    UpdateRefreshTimerText<public>(SecondsLeft : float):void =
        if (H := TimerHandle?):
            NewText := "[icon6]" + FormatGoatTimerText(SecondsLeft)
            if (NewText <> LastTimerText):
                set LastTimerText = NewText
                TextMgr.Update(H, text_display_update{Text := option{map{0 => NewText}}})

    SetRefreshTextVisible<public>(Visible : logic):void =
        if (Visible? and RefreshTextHidden?):
            if (E := LabelTextEntity?, M := E.GetComponent[mesh_component]):
                M.Show()
            if (E := TimerTextEntity?, M := E.GetComponent[mesh_component]):
                M.Show()
            set RefreshTextHidden = false
        else if (not Visible? and not RefreshTextHidden?):
            if (E := LabelTextEntity?, M := E.GetComponent[mesh_component]):
                M.Hide()
            if (E := TimerTextEntity?, M := E.GetComponent[mesh_component]):
                M.Hide()
            set RefreshTextHidden = true

    var StoredCharacters : []entity = array{}
    var SimEntity : ?entity = false
    var SpawnSlots<public> : [int]?entity = map{}

    SpawnLoop(VolumesLength : int)<suspends>:void=
        SpawnAllPointsInitial()

    SpawnAllPointsInitial():void=
        var EmptySlots : [int]?entity = map{}
        for (PointIdx -> FixedProp : SpawnPoints):
            if (set EmptySlots[PointIdx] = false) {}
        set SpawnSlots = EmptySlots
        set GuaranteedSlots = map{}
        set StoredCharacters = array{}
        if (SimulationEntity := SimEntity?):
            IsBetterZone : logic = IsBetterZoneInSubarea(Index)
            for (PointIdx -> FixedProp : SpawnPoints):
                if:
                    FoundRarity := GetRarityForSlot(PointIdx)?
                    FoundCharacter := GetRandomCharacterFromRarity(FoundRarity, ?ZoneHalf := option{IsBetterZone})?
                    FoundCollection := GetZoneEffectiveCollection()?
                then:
                    RandomTimeLeft := GetRandomFloat(RespawnInterval * 0.5, RespawnInterval)
                    QueueSpawn(FoundCharacter, FoundCollection, FixedProp, SimulationEntity, Self, RandomTimeLeft, 1, PointIdx)

    RespawnSlot(PointIdx : int):void=
        ReleaseGuaranteed(PointIdx)
        if:
            SimulationEntity := SimEntity?
            FixedProp := SpawnPoints[PointIdx]
            FoundRarity := GetRarityForSlot(PointIdx)?
            FoundCharacter := GetRandomCharacterFromRarity(FoundRarity, ?ZoneHalf := option{IsBetterZoneInSubarea(Index)})?
            FoundCollection := GetZoneEffectiveCollection()?
        then:
            QueueSpawn(FoundCharacter, FoundCollection, FixedProp, SimulationEntity, Self, RespawnInterval, 1, PointIdx)

    GetRarityForSlot(PointIdx : int)<transacts>:?character_rarity=
        if (IsVIPSpawnSlot(PointIdx)?):
            GetVIPZoneRarity()
        else:
            GetZoneRarity()

    GetZoneRarity()<transacts>:?character_rarity=
        if (Hardcoded := GetNormalWeightsForZone(Index)?):
            PickFromZoneWeights(Hardcoded)
        else:
            false

    GetVIPZoneRarity()<transacts>:?character_rarity=
        if (Hardcoded := GetVIPWeightsForZone(Index)?):
            PickFromZoneWeights(Hardcoded)
        else:
            false

    OnAgentEntersVolume(Agent:agent):void=
        if:
            AgentData := GetAgentData[Agent]
        then:
            AgentData.PlayerEvents.AreaEnteredEvent.Signal(area_entered_data{Agent := Agent, Rarities := array{}, ZoneIndex := Index})

    OnAgentExitsVolume(Agent:agent):void=
        if:
            AgentData := GetAgentData[Agent]
        then:
            AgentData.PlayerEvents.AreaExitedEvent.Signal(Agent)

    SpawnNPCFor<public>(Target : agent)<suspends> : void =
        loop:
            if (GetSimulationElapsedTime() >= SpawnLeaseUntil):
                break
            Sleep(0.1)
        MyLease := GetSimulationElapsedTime() + NPCSpawnLeaseSeconds
        set SpawnLeaseUntil = MyLease
        SpawnTransform := NPCSpawner.GetGlobalTransform()
        NPCSpawner.Reset()
        var MaybeNPC : ?agent = false
        race:
            block:
                Spawned := NPCSpawner.SpawnAt(SpawnTransform.Translation, ?Rotation := option{SpawnTransform.Rotation})
                set MaybeNPC = Spawned
            Sleep(NPCSpawnLeaseSeconds)
        if (NPCAgent := MaybeNPC?):
            if (set NPCVolumeMap[GetSession()][NPCAgent] = Self) {}
            if (set NPCTargetMap[GetSession()][NPCAgent] = Target) {}
            AddNPCToZoneBarriers(NPCAgent, Index)
            Target.ShowChaseUI()
            NPCSpawnAudio.Play()
        if (SpawnLeaseUntil = MyLease):
            set SpawnLeaseUntil = 0.0

AddNPCToZoneBarriers(NPCAgent : agent, ZoneIndex : int):void=
    Walls := GetWallsInZone(ZoneIndex)
    for (Wall : Walls):
        Wall.AddToBarrierIgnoreList(NPCAgent)

DelayedRespawnSlot<public>(Volume : custom_volume, PointIdx : int, Delay : float)<suspends>:void=
    Sleep(Delay)
    Volume.RespawnSlot(PointIdx)

var SpawnedTestProps<public> : weak_map(session, []creative_prop) = map{}

SpawnAllRegistryPropsTest<public>(Agent : agent)<suspends>:void =
    if:
        FortChar := Agent.GetFortCharacter[]
        FortEntity := FortChar.GetEntity[]
        PropMap := BrainrotPropMap[GetSession()]
    then:
        AnchorWT := FortEntity.GetGlobalTransform()
        O := AnchorWT.Translation
        SpawnCollections := array{ecollection2.Default, ecollection2.Gold, ecollection2.Diamond, ecollection2.Rainbow}
        Entries := for (N -> Inner : PropMap) { (N, Inner) }
        ColSpacing := 220.0
        HalfSpan := (Entries.Length - 1) * ColSpacing / 2.0
        for (ColIndex -> E : Entries):
            Name := E(0)
            Inner := E(1)
            BaseScale := ScalePropBase(ZoneCharacterScale, GetBrainrotPropScale(Name))
            for (RowIndex -> Collection : SpawnCollections):
                if (Asset := Inner[Collection]):
                    Pos := (/Verse.org/SpatialMath:)vector3{
                        Forward := O.Forward + 400.0 + RowIndex * 260.0,
                        Left := O.Left + ColIndex * ColSpacing - HalfSpan,
                        Up := O.Up
                    }
                    Xform := (/Verse.org/SpatialMath:)transform{
                        Translation := Pos,
                        Rotation := AnchorWT.Rotation,
                        Scale := BaseScale
                    }
                    SpawnResult := SpawnProp(Asset, SceneGraphTransformToDevice(Xform))
                    if (P := SpawnResult(0)?):
                        var Existing : []creative_prop = array{}
                        if (Cur := SpawnedTestProps[GetSession()]):
                            set Existing = Cur
                        if (set SpawnedTestProps[GetSession()] = Existing + array{P}) {}
                    Sleep(0.05)

ClearAllRegistryPropsTest<public>():void =
    if (Props := SpawnedTestProps[GetSession()]):
        for (P : Props):
            P.Dispose()
        if (set SpawnedTestProps[GetSession()] = array{}) {}

character_component<public> := class<final_super>(component):
    var TimeLeft<public> : float = 60.0
    GridCellIndex<public> : int = -1
    IsVIPSlot<public> : logic = false
    var Character<public> : inventory_character
    var CharacterProp<public> : ?creative_prop = false
    var TextEntity<public> : ?entity = false
    var LabelHandle<internal> : ?text_display_handle = false
    var TraitIconEntity<public> : ?entity = false
    var TraitIconHandle<internal> : ?text_display_handle = false
    var TextMgr<internal> : text_display_manager_device = text_display_manager_device{}
    var LastShownSeconds<public> : int = -1
    var TextHidden<public> : logic = false

    DisposeProp<public>():void =
        if (Prop := CharacterProp?):
            Prop.Dispose()
        set CharacterProp = false

    OnCharacterInteract<public>(Agent:agent):void=
        if (AgentData := GetAgentData[Agent]):
            if (AgentData.CurrentZoneIndex <> Character.VolumeIndex):
                GetEvent().AudioEvents.FailureAudioEvent.Signal(Agent)
                SpawnNotification(Agent, notification_type.Error, "You must be inside the zone to pick up this character")
            else if (IsVIPSlot? and not AgentData.BasicResources.HasVIP?):
                GetEvent().ShowVIPOfferEvent.Signal(Agent)
            else if (AgentData.IsCharacterStorageFull()?):
                GetEvent().AudioEvents.FailureAudioEvent.Signal(Agent)
                SpawnNotification(Agent, notification_type.Error, "Inventory is full!")
            else:
                AgentData.PlayerEvents.PickupCharacter.Signal(pickup_data{Agent := Agent, Character := Character, TimeLeft := TimeLeft})

GetCollectionArray<public>()<transacts>: []each_collection =
    if (Existing := CollectionArray[GetSession()]):
        return Existing
    else:
        AllCollections : []each_collection = array{
            collection_default{Weight := 93.0}
            collection_gold{Weight := 5.0}
            collection_diamond{Weight := 1.5}
            collection_rainbow{Weight := 0.5}
            collection_hacker{Weight := 0.0}
            collection_fire{Weight := 0.0}
            collection_galaxy{Weight := 0.0}
            collection_lava{Weight := 0.0}
        }
        if (set CollectionArray[GetSession()] = AllCollections) {}
        return AllCollections

GetZoneCollectionMultiplier<public>(ZoneIndex : int)<transacts>:float =
    var Mult : float = 1.0
    if (Volumes := VolumeMap[GetSession()], Vol := Volumes[ZoneIndex], Vol.CurrentCollection <> ecollection2.Tokyo, Vol.CurrentCollection <> ecollection2.Redmoon, Vol.CurrentCollection <> ecollection2.BlackWhite, Vol.CurrentCollection <> ecollection2.Lava):
        for (C : GetCollectionArray(), C.Collection = Vol.CurrentCollection):
            set Mult = C.Multiplier
    Mult

GetCharacterMap<public>()<transacts>: [character_rarity]each_character_rarity =
    if (Existing := CharacterMap[GetSession()]):
        return Existing
    else:

        AllRarities : []each_character_rarity = array{
            common_characters{}
            rare_characters{}
            epic_characters{}
            legendary_characters{}
            mythic_characters{}
            cosmic_characters{}
            secret_characters{}
            celestial_characters{}
            og_characters{}
            goat_characters{}
        }

        var NewMap :  [character_rarity]each_character_rarity = map{}
        for (RarityData : AllRarities):
            if. set NewMap[RarityData.Rarity] = RarityData
        if (set CharacterMap[GetSession()] = NewMap) {}
        return NewMap

character_manager_component := class<final_super>(component):

    @editable AllVolumes : []custom_volume = array{}
    @editable ChaseVolume : volume_device = volume_device{}
    @editable JailProp : creative_prop_asset = DefaultCreativePropAsset
    @editable GoatSpawnMessage : hud_message_device = hud_message_device{}

    var RoundSubscriptions : []cancelable = array{}
    var Initialized : logic = false
    var GoatTimerSeconds : float = GoatSpawnIntervalSeconds
    var GoatTimerTextEntity : ?entity = false
    var GoatTimerHandle<internal> : ?text_display_handle = false
    var TextMgr<internal> : text_display_manager_device = text_display_manager_device{}
    var LastGoatTimerText : string = ""

    OnBeginSimulation<override>():void =
        if:
            RoundManager := Entity.GetFortRoundManager[]
        then:
            SubscriptionStarted := RoundManager.SubscribeRoundStarted(OnFortRoundBegin)
            SubscriptionEnded := RoundManager.SubscribeRoundEnded(OnFortRoundEnd)
            set RoundSubscriptions = array{SubscriptionStarted, SubscriptionEnded}

    OnFortRoundEnd():void=
        if:
            set VolumeMap[GetSession()] = map{}
            set NPCVolumeMap[GetSession()] = map{}
            set NPCTargetMap[GetSession()] = map{}
            set EventCollectionOverride[GetSession()] = ecollection2.Default
        for (Sub : RoundSubscriptions):
            Sub.Cancel()
        if (RoundManager := Entity.GetFortRoundManager[]):
            SubStarted := RoundManager.SubscribeRoundStarted(OnFortRoundBegin)
            SubEnded := RoundManager.SubscribeRoundEnded(OnFortRoundEnd)
            set RoundSubscriptions = array{SubStarted, SubEnded}

    OnFortRoundBegin():void=
        if (not Initialized?, SimEntity := Entity.GetSimulationEntity[]):
            set Initialized = true
            spawn. StartRemoveLoop()
            spawn. CleanupLoop()
            spawn. SpawnProcessLoop()
            spawn. ZoneCollectionRefreshLoop()
            VolumesLength := AllVolumes.Length
            for (Index -> FoundVolume : AllVolumes):
                set FoundVolume.Index = Index
                set FoundVolume.SimEntity = option{SimEntity}
                FoundVolume.VolumeDevice.AgentEntersEvent.Subscribe(FoundVolume.OnAgentEntersVolume)
                FoundVolume.VolumeDevice.AgentExitsEvent.Subscribe(FoundVolume.OnAgentExitsVolume)
                spawn{FoundVolume.SpawnLoop(VolumesLength)}
            spawn{ GoatTimerTickLoop() }

        if (set SharedChaseVolume[GetSession()] = ChaseVolume) {}
        if (set SharedJailProp[GetSession()] = JailProp) {}
        if:
            set VolumeMap[GetSession()] = map{}
            set NPCVolumeMap[GetSession()] = map{}
            set NPCTargetMap[GetSession()] = map{}
        then:
            for (Index -> FoundVolume : AllVolumes):
                set FoundVolume.Index = Index
                if (set VolumeMap[GetSession()][FoundVolume.Index] = FoundVolume) {}
            spawn{ ListenForForcedSpawns() }

    GoatTimerTickLoop()<suspends>:void =
        Sleep(0.0)

        var MyGen : int = 1
        if (Cur := GoatTimerGen[GetSession()]):
            set MyGen = Cur + 1
        if (set GoatTimerGen[GetSession()] = MyGen) {}
        if (OldH := GoatTimerHandle?):
            TextMgr.Release(OldH)
        set GoatTimerHandle = false
        if (OldEnt := GoatTimerTextEntity?):
            OldEnt.RemoveFromParent()
        set GoatTimerTextEntity = false

        if (Sim := Entity.GetSimulationEntity[]):
            var TextXform : (/Verse.org/SpatialMath:)transform = Entity.GetGlobalTransform()
            set TextXform.Translation.Up += 200.0

            TextEntity := entity{}
            TextMesh := TextMaterialNeww.MakeText6RowMesh(TextEntity)
            TextEntity.AddComponents(array{TextMesh})
            Sim.AddEntities(array{TextEntity})
            TextEntity.SetGlobalTransform(TextXform)

            InitialText := FormatGoatTimerText(GoatTimerSeconds)
            set LastGoatTimerText = InitialText
            GoatSettings := text_display_settings{
                Text := map{0 => InitialText},
                UseEffects := false,
                Variant := text_display_variant.TextOnly,
                Rows := option{1},
                Fonts := option{map{0 => TextMaterialNeww.font_type.MontserratBold}},
                Style := DisplayMaterialSettings{
                    EnableFaceCamera := option{false},
                    TextSettings := TextMaterialSettings{
                        GlobalSettings := TextGlobalMaterialSettings{BaseHeight := option{50.0}},
                        RowsSettings := map{0 => RowMaterialSettings{Scale := option{1.5}}}
                    }
                }
            }
            MaybeGoatH := TextMgr.RegisterSceneGraph(TextMesh, GoatSettings, false, false)
            if (H := MaybeGoatH?):
                set GoatTimerHandle = option{H}
            set GoatTimerTextEntity = option{TextEntity}

        loop:
            Sleep(1.0)
            if (Cur := GoatTimerGen[GetSession()], Cur <> MyGen):
                return
            set GoatTimerSeconds -= 1.0
            if (GoatTimerSeconds <= 0.0):
                Entry := guaranteed_spawn_entry:
                    CharacterName := false
                    Collection := false
                    Rarity := character_rarity.Goat
                    TimeLeft := 300.0
                AddGuaranteedSpawnToZone(Entry)
                GoatSpawnMessage.SetDisplayTime(5.0)
                GoatSpawnMessage.Show()
                set GoatTimerSeconds = GoatSpawnIntervalSeconds
            if (H := GoatTimerHandle?):
                NewText := FormatGoatTimerText(GoatTimerSeconds)
                if (NewText <> LastGoatTimerText):
                    set LastGoatTimerText = NewText
                    TextMgr.Update(H, text_display_update{Text := option{map{0 => NewText}}})

PlayReceiveVFX(Agent : agent)<suspends>:void =
    if:
        FortChar := Agent.GetFortCharacter[]
        FortEntity := FortChar.GetEntity[]
        SimEntity := FortEntity.GetSimulationEntity[]
    then:
        Host := entity{}
        Host.SetOrigin of entity_origin:
            Entity := FortEntity
        Host.SetLocalTransform of (/Verse.org/SpatialMath:)transform:
            Translation := (/Verse.org/SpatialMath:)vector3{Forward := 0.0, Left := 0.0, Up := 0.0}
            Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(0.0, 0.0, 0.0)
            Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}
        SimEntity.AddEntities(array{Host})
        ReceiveParticles := RAPHIVFXPACKULTIMATEMEGAPROFESSIONAL.VFXAll.Powerups.Lightning.LightningPowerUpVFX1{Entity := Host}
        Host.AddComponents(array{ReceiveParticles})
        Sleep(2.0)
        Host.RemoveFromParent()

OnClaimVolumeEntered(Agent:agent):void=
    if (AgentData := GetAgentData[Agent]):
        using{AgentData}

        if (AgentData.IsBeingCaught?):
            return

        var CharactersToAdd : []inventory_character = array{}
        if (IsCarryingCharacter[]):
            set CharactersToAdd = CarryCharacterList
            for (CarryingCharacter : CarryCharacterList):
                CarryingCharacter.SpawnedEntity.RemoveFromParent()
                if:
                    CarryingCharacter.GridCellIndex >= 0
                    Volumes := VolumeMap[GetSession()]
                    OriginalVolume := Volumes[CarryingCharacter.VolumeIndex]
                then:
                    spawn{DelayedRespawnSlot(OriginalVolume, CarryingCharacter.GridCellIndex, 5.0)}
            set CarryCharacterList = array{}

            for (InstanceID -> CarryProp : CarryProps):
                CarryProp.Dispose()
            set CarryProps = map{}

            for (Character : CharactersToAdd):
                if (Character.IsLuckyRot?):
                    var CarriedCollection : ?each_collection = false
                    if (Character.Collection.Collection <> ecollection2.Default):
                        set CarriedCollection = option{Character.Collection}
                    LRItem := inventory_luckyblock:
                        InstanceID := GetNextInstanceID()
                        LuckyBlockRarity := Character.Rarity
                        Collection := CarriedCollection
                        Traits := Character.Traits
                    set LRItem.IsLuckyRot = true
                    set LRItem.Texture = ToLuckyRotTexture(Character.Rarity)
                    AgentData.TryAddItem(LRItem)
                else:
                    AgentData.TryAddItem(MakeInventoryItemCharacter(Character))

            GetEvent().AudioEvents.CharacterCollectAudioEvent.Signal(Agent)
            spawn{PlayReceiveVFX(Agent)}

            HideDropWidget(Agent)

            RespawnAllWallsForPlayer(Agent)

OnCharacterPickup<public>(PickupData : pickup_data):void=
    Agent := PickupData.Agent
    Character := PickupData.Character

    if:
        AgentData := GetAgentData[Agent]
        using{AgentData}
        CurrentTaking := CarryCharacterList.Length
        CurrentTaking < BasicResources.CarryCapacity
        Volume := GetVolume[Character.VolumeIndex]
        FoundIndex := Volume.StoredCharacters.Find[Character.SpawnedEntity]
        RemovedArr := Volume.StoredCharacters.RemoveElement[FoundIndex]
    then:
        CharacterEntity := Character.SpawnedEntity

        if (CharComp := CharacterEntity.GetComponent[character_component]):
            if (CharComp.GridCellIndex >= 0):
                if (set Volume.SpawnSlots[CharComp.GridCellIndex] = false) {}
                Volume.ReleaseGuaranteed(CharComp.GridCellIndex)
            CharComp.DisposeProp()
            if (H := CharComp.LabelHandle?):
                CharComp.TextMgr.Release(H)
            set CharComp.LabelHandle = false
            if (TH := CharComp.TraitIconHandle?):
                CharComp.TextMgr.Release(TH)
            set CharComp.TraitIconHandle = false
        CharacterEntity.RemoveFromParent()
        set Volume.StoredCharacters = RemovedArr

        if:
            CurrentHoldingSlot := AgentData.GetCurrentHoldingHotbarSlot()?
            not CurrentHoldingSlot.IsEmpty[]
        then:
            CurrentHoldingSlot.RemoveHoldingHotbarSlot(Agent)

        AddCharacterToPlayerHead(PickupData, character_type.New)
        GetEvent().AudioEvents.CharacterVoiceAudioEvent.Signal(character_voice_payload{Agent := Agent, CharacterName := Character.Name})
        GrantRarityXp(Agent, Character.Rarity)

        ShowDropWidget(Agent)
        if (not AgentData.IsNPCImmune?):
            spawn{Volume.SpawnNPCFor(Agent)}
    else:
        GetEvent().AudioEvents.FailureAudioEvent.Signal(Agent)
        if (AgentData := GetAgentData[Agent], AgentData.CarryCharacterList.Length >= AgentData.BasicResources.CarryCapacity):
            SpawnNotification(Agent, notification_type.Error, "Not enough carry capacity")
        else:
            SpawnNotification(Agent, notification_type.Error, "Cannot pick up character")

character_type<public> := enum:
    New
    AlreadyOwned

AddCharacterToPlayerHead<public>(PickupData : pickup_data, CharacterType : character_type):void=
    Agent := PickupData.Agent
    Character := PickupData.Character
    if:
        AgentData := GetAgentData[Agent]
        FortCharacter := Agent.GetFortCharacter[]
        FortEntity := FortCharacter.GetEntity[]
        SimEntity := FortEntity.GetSimulationEntity[]
    then:
        using{AgentData}

        if (CarryCharacterList.Length >= BasicResources.CarryCapacity):
            return

        HoldingEntity := entity{}
        HoldingEntity.SetOrigin of entity_origin:
            Entity := FortEntity

        HoldingEntity.SetLocalTransform of (/Verse.org/SpatialMath:)transform:
            Translation := (/Verse.org/SpatialMath:)vector3{Forward := 100.0, Left := -70.0, Up := 80.0}
            Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(HeldCharacterRotation)
            Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}

        SimEntity.AddEntities(array{HoldingEntity})

        MaybePropAsset := GetBrainrotPropAsset(Character.Name, Character.Collection.Collection)
        var MaybeCarryProp : ?creative_prop = false
        var FollowAnchor : entity = HoldingEntity
        CarryScale := ScalePropBase(HeldCharacterScale, GetBrainrotPropScale(Character.Name))
        if (PropAsset := MaybePropAsset?):
            PivotAnchor := entity{}
            PivotAnchor.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := GetBrainrotPropPivotFor(Character.Name)})
            HoldingEntity.AddEntities(array{PivotAnchor})
            set FollowAnchor = PivotAnchor
            AnchorWT := PivotAnchor.GetGlobalTransform()
            InitialPropTransform := (/Verse.org/SpatialMath:)transform{
                Translation := AnchorWT.Translation,
                Rotation := AnchorWT.Rotation,
                Scale := CarryScale
            }
            SpawnResult := SpawnProp(PropAsset, SceneGraphTransformToDevice(InitialPropTransform))
            if (P := SpawnResult(0)?):
                set MaybeCarryProp = option{P}
        else:
            CharMeshEntity := Character.Entity{}
            if (CharacterMesh := CharMeshEntity.GetComponent[mesh_component]):
                Mat := MakeMaterialFromCharacter(Character.Name)
                SetCharacterMaterial(CharacterMesh, Mat)
                UpdateMaterialFromCollection(CharacterMesh, Character.Collection.Collection)
                if (VisualFX := CollectionToVFX(Character.Collection.Collection, CharMeshEntity)?):
                    HoldingEntity.AddComponents(array{VisualFX})
            HoldingEntity.AddEntities(array{CharMeshEntity})
            MeshLocal := CharMeshEntity.GetLocalTransform()
            CharMeshEntity.SetLocalTransform of (/Verse.org/SpatialMath:)transform:
                Translation := MeshLocal.Translation
                Rotation := MeshLocal.Rotation
                Scale := CarryScale

        (local:)HoldingCharacter := MakeHoldingCharacter(Character, HoldingEntity, PickupData.TimeLeft)
        AttachTraitAura(HoldingEntity, (local:)HoldingCharacter.Traits)

        case (CharacterType):
            character_type.New =>
                set CarryCharacterList += array{(local:)HoldingCharacter}
                UpdateCarryCharacterOffsets(CarryCharacterList)
                NotifyTutorialAction(Agent, tutorial_action.PickUpBrainrot)
            character_type.AlreadyOwned =>
                set (agent_data:)HoldingCharacter = option{(local:)HoldingCharacter}
                NotifyTutorialAction(Agent, tutorial_action.PickUpBrainrot)

        if (P := MaybeCarryProp?):
            if (set AgentData.CarryProps[Character.InstanceID] = P) {}
            spawn{FollowCarryProp(P, FollowAnchor, Agent, Character.InstanceID, CarryScale)}

FollowCarryProp(Prop : creative_prop, Anchor : entity, Agent : agent, InstanceID : int, FinalScale : (/Verse.org/SpatialMath:)vector3)<suspends>:void =
    UpdateInterval : float = 0.03
    MoveDuration : float = 0.05
    loop:
        var StillCarrying : logic = false
        if (AgentData := GetAgentData[Agent]):
            for (C : AgentData.CarryCharacterList):
                if (C.InstanceID = InstanceID):
                    set StillCarrying = true
            if (HC := AgentData.HoldingCharacter?, HC.InstanceID = InstanceID):
                set StillCarrying = true
        if (not StillCarrying?):
            break
        AnchorWT := Anchor.GetGlobalTransform()
        TargetXform := (/Verse.org/SpatialMath:)transform{
            Translation := AnchorWT.Translation,
            Rotation := AnchorWT.Rotation,
            Scale := FinalScale
        }
        DeviceXform := SceneGraphTransformToDevice(TargetXform)
        spawn{Prop.MoveTo(DeviceXform, MoveDuration)}
        Sleep(UpdateInterval)
    Prop.Dispose()
    if (AgentData := GetAgentData[Agent]):
        var NewMap : [int]creative_prop = map{}
        for (K -> V : AgentData.CarryProps):
            if (K <> InstanceID):
                if (set NewMap[K] = V) {}
        set AgentData.CarryProps = NewMap

UpdateCarryCharacterOffsets<public>((local:)Characters : []inventory_character):void=
    CarryCount := (local:)Characters.Length
    if (CarryCount <= 1):
        return
    HorizontalSpacing := 100.0
    ForwardBias := 100.0
    LateralBias := -70.0
    VerticalOffset := 80.0
    HalfSpan := (CarryCount - 1) * 0.5
    for (Index -> Char : (local:)Characters):
        LeftOffset := (Index * 1.0 - HalfSpan) * HorizontalSpacing + LateralBias
        Char.SpawnedEntity.SetLocalTransform of (/Verse.org/SpatialMath:)transform:
            Translation := (/Verse.org/SpatialMath:)vector3{Forward := ForwardBias, Left := LeftOffset, Up := VerticalOffset}
            Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(HeldCharacterRotation)
            Scale := Char.SpawnedEntity.GetGlobalTransform().Scale

SelectSpawnWeight<public>(C : each_character, ZoneHalf : ?logic)<transacts>:float =
    if (Better := ZoneHalf?):
        if (Better?) then C.BetterWeight else C.WorseWeight
    else:
        C.Weight

LuckStrength : float = 0.2
LuckMinExp : float = 0.3

LuckExponent(ZoneHalf : ?logic, LuckMult : float)<transacts>:float =
    if (ZoneHalf?, LuckMult > 1.0):
        Max(1.0 / (1.0 + (LuckMult - 1.0) * LuckStrength), LuckMinExp)
    else:
        1.0

LuckyWeight(C : each_character, ZoneHalf : ?logic, LuckExp : float)<transacts>:float =
    Pow(SelectSpawnWeight(C, ZoneHalf), LuckExp)

GetRandomCharacterFromRarity<public>(InRarity : character_rarity, ?ExcludeLuckyRots : logic = false, ?ZoneHalf : ?logic = false)<transacts>:?each_character=
    if:
        RarityData := GetCharacterMap()[InRarity]
        RarityData.AllCharacters.Length > 0
    then:
        var Filtered : []each_character = array{}
        for (Character : RarityData.AllCharacters, not (ExcludeLuckyRots? and Character.IsLuckyRot?)):
            set Filtered += array{Character}
        if (Filtered.Length <= 0):
            return false
        LuckExp := LuckExponent(ZoneHalf, GetEventLuckMult())
        var TotalWeight : float = 0.0
        for (C : Filtered):
            set TotalWeight += LuckyWeight(C, ZoneHalf, LuckExp)
        if (TotalWeight <= 0.0):
            return false
        RandomValue := GetRandomFloat(0.0, TotalWeight)
        var CurrentWeight : float = 0.0
        for (C : Filtered):
            set CurrentWeight += LuckyWeight(C, ZoneHalf, LuckExp)
            if (RandomValue <= CurrentWeight):
                return option{C}
    false

GetRandomRareSecretCharacterName<public>()<transacts>:?string=
    for (I := 0..20):
        if (SecretCharacter := GetRandomCharacterFromRarity(character_rarity.Secret)?):
            if (SecretCharacter.Weight <= 3.0):
                return option{SecretCharacter.Name}

    if (FallbackSecretCharacter := GetRandomCharacterFromRarity(character_rarity.Secret)?):
        return option{FallbackSecretCharacter.Name}
    false

FormatCountdownText<public>(SecondsLeft : int):string=
    SafeSeconds := if (SecondsLeft < 0) then 0 else SecondsLeft
    if (SafeSeconds >= 60):
        if (Minutes := Quotient[SafeSeconds, 60]):
            RemainingSeconds := SafeSeconds - (Minutes * 60)
            if (RemainingSeconds < 10):
                return "{Minutes}:0{RemainingSeconds}"
            return "{Minutes}:{RemainingSeconds}"

    "{SafeSeconds}"

GetRandomCollection<public>()<transacts>:?each_collection=

        CollectionsArr := GetCollectionArray()
        var TotalWeight : float = 0.0
        for (Collection : CollectionsArr):
            set TotalWeight += Collection.Weight
        RandomValue := GetRandomFloat(0.0, TotalWeight)
        var CurrentWeight : float = 0.0
        for (Collection : CollectionsArr):
            set CurrentWeight += Collection.Weight
            if (RandomValue <= CurrentWeight):
                return option{Collection}
    false

GrantRandomSkillSpawnCharacter<public>(Agent : agent, Rarity : character_rarity, Col : each_collection):void =
    if (AD := GetAgentData[Agent], Char := GetRandomCharacterFromRarity(Rarity, ?ExcludeLuckyRots := true)?):
        InventoryChar := inventory_character:
            Name := Char.Name
            InstanceID := GetNextInstanceID()
            Texture := Char.Texture
            Entity := Char.Entity
            Height := Char.Height
            MoneyPerSecond := CalculateMoneyPerSecond(Char.MoneyPerSecond, Col.Multiplier, 1)
            Rarity := Char.Rarity
            Level := 1
            SpawnedEntity := entity{}
            Collection := Col
            VolumeIndex := -1
            Traits := array{}
        AD.TryAddItem(MakeInventoryItemCharacter(InventoryChar))
        GrantRarityXp(Agent, Char.Rarity)
        GetEvent().AudioEvents.CharacterVoiceAudioEvent.Signal(character_voice_payload{Agent := Agent, CharacterName := Char.Name})

GetDefaultCollection<public>()<transacts>:?each_collection=
        CollectionsArr := GetCollectionArray()
        for (Collection : CollectionsArr):
            if (Collection.Collection = ecollection2.Default):
                return option{Collection}

        if (FirstCollection := CollectionsArr[0]):
            return option{FirstCollection}
    false

GetDefault<public>():each_collection=
    CollectionsArr := GetCollectionArray()
    for (Collection : CollectionsArr):
        if (Collection.Collection = ecollection2.Default):
            return Collection

    collection_default{}

BuildBrainrotLabel(ParentEntity : entity, Character : each_character, SpawnedCharacter : inventory_character, CharacterData : character_component, TimerText : string):void =
    TextEntity := entity{}
    TextComponent := TextMaterialNeww.MakeText6RowMesh(TextEntity)
    TextEntity.AddComponents(array{TextComponent})
    TextEntity.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := (/Verse.org/SpatialMath:)vector3{Left := 0.0, Forward := 0.0, Up := GetHeight(Character.Height) + GetTextHeight(Character)}})
    set CharacterData.TextEntity = option{TextEntity}
    UseRainbow : logic = if (SpawnedCharacter.Collection.Collection = ecollection2.Rainbow) then true else false
    CollectionStr : string = ToString(SpawnedCharacter.Collection.Collection)
    CollectionRow : string = if (UseRainbow?) then "<1>{CollectionStr}</>" else CollectionStr

    IsVIP : logic = CharacterData.IsVIPSlot
    NameRow : string = if (IsVIP?) then "[icon7]{SpawnedCharacter.Name}" else SpawnedCharacter.Name
    NameRowSettings : RowMaterialSettings =
        if (IsVIP?):
            RowMaterialSettings{Scale := option{0.33}, TextColor1 := option{color{R := 1.0, G := 0.95, B := 0.0}}, TextColor2 := option{color{R := 1.0, G := 0.95, B := 0.0}}}
        else:
            RowMaterialSettings{Scale := option{0.33}}

    Settings := text_display_settings{
        Text := map{0 => TimerText, 1 => CollectionRow, 2 => NameRow, 3 => RarityEffectRow(SpawnedCharacter.Rarity), 4 => "${Abbreviate(GetTraitedMoneyPerSecond(SpawnedCharacter), 1, false)}/s", 5 => "Lvl. {SpawnedCharacter.Level}"},
        UseEffects := true,
        Variant := text_display_variant.TextOnly,
        Rows := option{6},
        Fonts := option{map{0 => TextMaterialNeww.font_type.MontserratBold, 1 => TextMaterialNeww.font_type.MontserratBold, 2 => TextMaterialNeww.font_type.MontserratBold, 3 => TextMaterialNeww.font_type.MontserratBold, 4 => TextMaterialNeww.font_type.MontserratBold, 5 => TextMaterialNeww.font_type.MontserratBold}},
        Style := DisplayMaterialSettings{
            EnableFaceCamera := option{true},
            TextSettings := TextMaterialSettings{
                GlobalSettings := TextGlobalMaterialSettings{BaseHeight := option{73.0}},
                RowsSettings := map{
                    0 => RowMaterialSettings{Scale := option{0.33}, TextColor1 := option{color{R := 1.0, G := 0.0, B := 0.0}}, TextColor2 := option{color{R := 1.0, G := 0.0, B := 0.0}}},
                    1 => RowMaterialSettings{Scale := option{0.33}, TextColor1 := option{ToCollectionTextColor(SpawnedCharacter.Collection.Collection)}, TextColor2 := option{ToCollectionTextColor(SpawnedCharacter.Collection.Collection)}},
                    2 => NameRowSettings,
                    3 => RowMaterialSettings{Scale := option{0.33}, TextColor1 := option{ToColor(SpawnedCharacter.Rarity)}, TextColor2 := option{ToColor2(SpawnedCharacter.Rarity)}},
                    4 => RowMaterialSettings{Scale := option{0.33}, TextColor1 := option{color{R := 0.0, G := 1.0, B := 0.0}}, TextColor2 := option{color{R := 0.0, G := 1.0, B := 0.0}}},
                    5 => RowMaterialSettings{Scale := option{0.33}, TextColor1 := option{color{R := 1.0, G := 0.95, B := 0.0}}, TextColor2 := option{color{R := 1.0, G := 0.95, B := 0.0}}}
                }
            }
        }
    }
    MaybeH := CharacterData.TextMgr.RegisterSceneGraph(TextComponent, Settings, false, false)
    if (H := MaybeH?):
        set CharacterData.LabelHandle = option{H}
    ParentEntity.AddEntities(array{TextEntity})

    if (SpawnedCharacter.HasAnyTrait[]):
        IconEnt := entity{}
        IconComp := TextMaterialNeww.MakeText6RowMesh(IconEnt)
        IconEnt.AddComponents(array{IconComp})
        IconEnt.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := (/Verse.org/SpatialMath:)vector3{Left := 0.0, Forward := 0.0, Up := GetHeight(Character.Height) + GetTextHeight(Character) + 90.0}})
        set CharacterData.TraitIconEntity = option{IconEnt}
        IconSettings := text_display_settings{
            Text := map{0 => GetTraitsGlyph(SpawnedCharacter.Traits)},
            UseEffects := false,
            Variant := text_display_variant.TextOnly,
            Rows := option{1},
            Fonts := option{map{0 => TextMaterialNeww.font_type.MontserratBold}},
            Style := DisplayMaterialSettings{
                EnableFaceCamera := option{true},
                TextSettings := TextMaterialSettings{
                    GlobalSettings := TextGlobalMaterialSettings{BaseHeight := option{73.0}},
                    RowsSettings := map{0 => RowMaterialSettings{Scale := option{0.33}}}
                }
            }
        }
        MaybeIconH := CharacterData.TextMgr.RegisterSceneGraph(IconComp, IconSettings, false, false)
        if (IconH := MaybeIconH?):
            set CharacterData.TraitIconHandle = option{IconH}
        ParentEntity.AddEntities(array{IconEnt})

SpawnCharacter<public>(Character : each_character, Collection : each_collection, SpawnPointEntity : entity, SimEntity : entity, Volume : custom_volume):void=
    ParentEntity := entity{}
    SpawnPointEntity.AddEntities(array{ParentEntity})
    ParentEntity.SetLocalTransform((/Verse.org/SpatialMath:)transform{
        Translation := (/Verse.org/SpatialMath:)vector3{},
        Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(ZoneCharacterRotation),
        Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}
    })

    MaybePropAsset := GetBrainrotPropAsset(Character.Name, Collection.Collection)

    if (not MaybePropAsset?):
        CharacterEntity := Character.Entity{}
        if (CharacterMesh := CharacterEntity.GetComponent[mesh_component]):
            Mat := MakeMaterialFromCharacter(Character.Name)
            SetCharacterMaterial(CharacterMesh, Mat)
            UpdateMaterialFromCollection(CharacterMesh, Collection.Collection)

        if (VisualFX := CollectionToVFX(Collection.Collection, CharacterEntity)?):
            ParentEntity.AddComponents(array{VisualFX})

        ParentEntity.AddEntities(array{CharacterEntity})
        CharLocal := CharacterEntity.GetLocalTransform()
        CharacterEntity.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := CharLocal.Translation, Rotation := CharLocal.Rotation, Scale := ZoneCharacterScale})

    RandomLevel := 1
    NewInstanceID := GetNextInstanceID()
    SpawnedCharacter := MakeInventoryCharacter(Character, Collection, RandomLevel, ParentEntity, NewInstanceID, Volume.Index, -1)
    CharacterData := character_component{Entity := ParentEntity, Character := SpawnedCharacter, IsVIPSlot := false}
    ParentEntity.AddComponents(array{CharacterData})

    InteractableEntity :=EP_Basic_Interactable{}
    if (InteractComp := InteractableEntity.GetComponent[custom_interactable_component]):
        Msg := CreateMessage("Pick up character")
        set InteractComp.ToCall = option{CharacterData.OnCharacterInteract}
        set InteractComp.InteractTxt = option{Msg}
        set InteractComp.AllowWhileCarrying = true
    ParentEntity.AddEntities(array{InteractableEntity})

    BuildBrainrotLabel(ParentEntity, Character, SpawnedCharacter, CharacterData, "[icon6]60s")

    if (PropAsset := MaybePropAsset?):
        PropAnchor := entity{}
        PropAnchor.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := GetBrainrotPropPivotFor(Character.Name), Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(GetBrainrotPropYaw(), 0.0, 0.0), Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}})
        ParentEntity.AddEntities(array{PropAnchor})
        PropWT := PropAnchor.GetGlobalTransform()
        PropZoneScale := ScalePropBase(ZoneCharacterScale, GetBrainrotPropScale(Character.Name))
        PropTransform := (/Verse.org/SpatialMath:)transform{Translation := PropWT.Translation, Rotation := PropWT.Rotation, Scale := PropZoneScale}
        SpawnResult := SpawnProp(PropAsset, SceneGraphTransformToDevice(PropTransform))
        if (P := SpawnResult(0)?):
            set CharacterData.CharacterProp = option{P}

    set Volume.StoredCharacters += array{ParentEntity}

SpawnCharacterWithTime<public>(Character : each_character, Collection : each_collection, SpawnPointEntity : entity, SimEntity : entity, Volume : custom_volume, TimeLeft : float, Level : int, GridCellIndex : int):void=
    ParentEntity := entity{}
    SpawnPointEntity.AddEntities(array{ParentEntity})
    ParentEntity.SetLocalTransform((/Verse.org/SpatialMath:)transform{
        Translation := (/Verse.org/SpatialMath:)vector3{},
        Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(ZoneCharacterRotation),
        Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}
    })

    MaybePropAsset := GetBrainrotPropAsset(Character.Name, Collection.Collection)

    if (not MaybePropAsset?):
        CharacterEntity := Character.Entity{}
        if (CharacterMesh := CharacterEntity.GetComponent[mesh_component]):
            Mat := MakeMaterialFromCharacter(Character.Name)
            SetCharacterMaterial(CharacterMesh, Mat)
            UpdateMaterialFromCollection(CharacterMesh, Collection.Collection)

        if (VisualFX := CollectionToVFX(Collection.Collection, CharacterEntity)?):
            ParentEntity.AddComponents(array{VisualFX})

        ParentEntity.AddEntities(array{CharacterEntity})
        CharLocal := CharacterEntity.GetLocalTransform()
        CharacterEntity.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := CharLocal.Translation, Rotation := CharLocal.Rotation, Scale := ZoneCharacterScale})

    NewInstanceID := GetNextInstanceID()
    SpawnedCharacter := MakeInventoryCharacter(Character, Collection, Level, ParentEntity, NewInstanceID, Volume.Index, GridCellIndex)
    CharacterData := character_component{Entity := ParentEntity, Character := SpawnedCharacter, TimeLeft := TimeLeft, GridCellIndex := GridCellIndex, IsVIPSlot := Volume.IsVIPSpawnSlot(GridCellIndex)}
    ParentEntity.AddComponents(array{CharacterData})

    InteractableEntity :=Entities.EP_Basic_Interactable{}
    if (InteractComp := InteractableEntity.GetComponent[custom_interactable_component]):
        Msg := CreateMessage("Pick up character")
        set InteractComp.ToCall = option{CharacterData.OnCharacterInteract}
        set InteractComp.InteractTxt = option{Msg}
        set InteractComp.AllowWhileCarrying = true
    ParentEntity.AddEntities(array{InteractableEntity})

    TimeSeconds := if (R := Round[TimeLeft]) then R else 60
    BuildBrainrotLabel(ParentEntity, Character, SpawnedCharacter, CharacterData, "[icon6]{TimeSeconds}s")

    if (PropAsset := MaybePropAsset?):
        PropAnchor := entity{}
        PropAnchor.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := GetBrainrotPropPivotFor(Character.Name), Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(GetBrainrotPropYaw(), 0.0, 0.0), Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}})
        ParentEntity.AddEntities(array{PropAnchor})
        PropWT := PropAnchor.GetGlobalTransform()
        PropZoneScale := ScalePropBase(ZoneCharacterScale, GetBrainrotPropScale(Character.Name))
        PropTransform := (/Verse.org/SpatialMath:)transform{Translation := PropWT.Translation, Rotation := PropWT.Rotation, Scale := PropZoneScale}
        SpawnResult := SpawnProp(PropAsset, SceneGraphTransformToDevice(PropTransform))
        if (P := SpawnResult(0)?):
            set CharacterData.CharacterProp = option{P}

    if (GridCellIndex >= 0):
        EvictSlotOccupant(Volume, GridCellIndex, ParentEntity)
        if (set Volume.SpawnSlots[GridCellIndex] = option{ParentEntity}) {}
    set Volume.StoredCharacters += array{ParentEntity}

MakeMaterialFromLuckyBlock<public>(BlockRarity : character_rarity):material=
    case(BlockRarity):
        character_rarity.Cosmic => return WBP.HeightMeter.M_HeightLevel4{}
        character_rarity.Celestial => return WBP.HeightMeter.M_HeightLevel2{}
        character_rarity.Divine => return WBP.HeightMeter.M_HeightLevel3{}
        character_rarity.OG => return WBP.HeightMeter.M_HeightLevel3{}
        character_rarity.Goat => return WBP.HeightMeter.M_HeightLevel3{}
        _ => return Brainrot_Megapack._MATERIALS.MI_Rainbow1{}

SetLuckyBlockMaterial<public>(CharacterMesh : mesh_component, Mat : material):void=
    if (LR := LuckyBlcok.LuckyRandom[CharacterMesh]):
        set LR.M_HeightLevel2 = Mat
    if (LC := LuckyBlcok.LuckyCosmic[CharacterMesh]):
        set LC.M_HeightLevel2 = Mat
    if (LCe := LuckyBlcok.LuckyCelestial[CharacterMesh]):
        set LCe.M_HeightLevel2 = Mat
    if (LD := LuckyBlcok.LuckyDivine[CharacterMesh]):
        set LD.M_HeightLevel2 = Mat
    if (LuckyBlockMesh := Meshes.LuckyBlock.Final.SM_LuckyBlock[CharacterMesh]):
        set LuckyBlockMesh.M_LuckyBlock = Mat
        set LuckyBlockMesh.M_LuckyBlock_Wing = Mat
        set LuckyBlockMesh.M_LuckyBlock_Corner = Mat

SetLuckyBlockCollectionMaterial<public>(CharacterMesh : mesh_component, Collection : ecollection2):void=
    CollectionMat := Meshes.LuckyBlock.Final.MI_LuckyBlock_Collection{}
    set CollectionMat.Collection = CollectionToInt(Collection) * 1.0
    set CollectionMat.LuckyColor = ToColor(Collection)
    if (LR := LuckyBlcok.LuckyRandom[CharacterMesh]):
        set LR.M_HeightLevel2 = CollectionMat
    if (LC := LuckyBlcok.LuckyCosmic[CharacterMesh]):
        set LC.M_HeightLevel2 = CollectionMat
    if (LCe := LuckyBlcok.LuckyCelestial[CharacterMesh]):
        set LCe.M_HeightLevel2 = CollectionMat
    if (LD := LuckyBlcok.LuckyDivine[CharacterMesh]):
        set LD.M_HeightLevel2 = CollectionMat
    if (LuckyBlockMesh := Meshes.LuckyBlock.Final.SM_LuckyBlock[CharacterMesh]):
        set LuckyBlockMesh.M_LuckyBlock = CollectionMat
        set LuckyBlockMesh.M_LuckyBlock_Wing = CollectionMat
        set LuckyBlockMesh.M_LuckyBlock_Corner = CollectionMat

FormatGoatTimerText<public>(Seconds : float)<transacts>:string =
    var Clamped : float = if (Seconds < 0.0) then 0.0 else Seconds
    var TotalSecs : int = 0
    if (R := Int[Clamped]):
        set TotalSecs = R
    var Hours : int = 0
    if (H := Quotient[TotalSecs, 3600]):
        set Hours = H
    Remainder := TotalSecs - (Hours * 3600)
    var Mins : int = 0
    if (M := Quotient[Remainder, 60]):
        set Mins = M
    Secs := Remainder - (Mins * 60)
    if (Hours > 0):
        "{Hours}h {Mins}m {Secs}s"
    else:
        "{Mins}m {Secs}s"

IsAliveCharacterEntity<public>(E : entity)<transacts><decides>:void =
    if (CC := E.GetComponent[character_component]):
        CC.TimeLeft > 0.0
    else:
        true

StartRemoveLoop()<suspends>:void=
    var LastTime : float = GetSimulationElapsedTime()
    loop:
        Sleep(1.0)
        CurrentTime := GetSimulationElapsedTime()
        DeltaTime := CurrentTime - LastTime
        set LastTime = CurrentTime
        if (Volumes := VolumeMap[GetSession()]):
            PlayerPositions :=
                if (FirstVol := Volumes[0], Sim := FirstVol.SimEntity?, Playspace := Sim.GetPlayspaceForEntity[]):
                    for (P : Playspace.GetPlayers(), FC := P.GetFortCharacter[]):
                        FromTransform(FC.GetTransform()).Translation
                else:
                    array{}
            for (Volume : Volumes):

                var AnyCharExpired : logic = false
                for (CharacterEntity : Volume.StoredCharacters):
                    if (CharacterComponent := CharacterEntity.GetComponent[character_component]):
                        set CharacterComponent.TimeLeft -= DeltaTime
                        if (CharacterComponent.TimeLeft <= 0.0):
                            QueueCleanup(CharacterEntity, true)
                            set AnyCharExpired = true
                            if (CharacterComponent.GridCellIndex >= 0):
                                Volume.RespawnSlot(CharacterComponent.GridCellIndex)
                        else:
                            var IsVisibleToPlayer : logic = false
                            CharPos := CharacterEntity.GetGlobalTransform().Translation
                            for (PPos : PlayerPositions):
                                if ((/Verse.org/SpatialMath:)Distance(PPos, CharPos) <= Volume.TextViewDistance):
                                    set IsVisibleToPlayer = true

                            if (Text := CharacterComponent.TextEntity?):
                                if (IsVisibleToPlayer? and CharacterComponent.TextHidden?):
                                    if (MeshComp := Text.GetComponent[mesh_component]):
                                        MeshComp.Show()
                                    if (TE := CharacterComponent.TraitIconEntity?, TMesh := TE.GetComponent[mesh_component]):
                                        TMesh.Show()
                                    set CharacterComponent.TextHidden = false
                                else if (not IsVisibleToPlayer? and not CharacterComponent.TextHidden?):
                                    if (MeshComp := Text.GetComponent[mesh_component]):
                                        MeshComp.Hide()
                                    if (TE := CharacterComponent.TraitIconEntity?, TMesh := TE.GetComponent[mesh_component]):
                                        TMesh.Hide()
                                    set CharacterComponent.TextHidden = true

                            if (IsVisibleToPlayer?):
                                TimeSeconds := if (R := Round[CharacterComponent.TimeLeft]) then R else 0
                                if (TimeSeconds <> CharacterComponent.LastShownSeconds):
                                    set CharacterComponent.LastShownSeconds = TimeSeconds
                                    if (H := CharacterComponent.LabelHandle?):
                                        CharacterComponent.TextMgr.Update(H, text_display_update{Text := option{map{0 => "[icon6]{TimeSeconds}s"}}, PreserveUnsetRows := true})
                Sleep(0.0)

                if (AnyCharExpired?):
                    set Volume.StoredCharacters = for:
                        CharacterEntity : Volume.StoredCharacters
                        IsAliveChar := IsAliveCharacterEntity[CharacterEntity]
                    do:
                        CharacterEntity

SpawnProcessLoop()<suspends>:void =
    CompactThreshold : int = 32
    BatchSize : int = 5

    loop:
        Queue := GetPendingSpawns()
        var ReadIdx : int = 0
        if (Existing := SpawnReadIndex[GetSession()]):
            set ReadIdx = Existing

        QueueLen := Queue.Length

        var Processed : int = 0
        loop:
            if (Processed >= BatchSize):
                break
            if (ReadIdx >= QueueLen):
                break
            if (Entry := Queue[ReadIdx]):
                ProcessSpawnEntryPhased(Entry)
            set ReadIdx += 1
            set Processed += 1

        if (set SpawnReadIndex[GetSession()] = ReadIdx) {}

        if (ReadIdx >= CompactThreshold):
            # Read the queue again so compaction keeps entries added while processing this batch.
            LiveQueue := GetPendingSpawns()
            var Remaining : []pending_spawn_entry = array{}
            for (I := ReadIdx..LiveQueue.Length - 1):
                if (Q := LiveQueue[I]):
                    set Remaining += array{Q}
            if (set PendingSpawns[GetSession()] = Remaining) {}
            if (set SpawnReadIndex[GetSession()] = 0) {}

        if (ReadIdx >= QueueLen):
            Sleep(0.5)
        else:
            Sleep(0.05)

ProcessSpawnEntryPhased(Entry : pending_spawn_entry)<suspends>:void =
    Character := Entry.Character
    Collection := Entry.Collection
    SpawnPointEntity := Entry.SpawnPointEntity
    SimEntity := Entry.SimEntity
    Volume := Entry.Volume
    TimeLeft := Entry.TimeLeft
    Level := if (Entry.Level >= 0) then Entry.Level else 1

    ParentEntity := entity{}
    SpawnPointEntity.AddEntities(array{ParentEntity})
    ParentEntity.SetLocalTransform((/Verse.org/SpatialMath:)transform{
        Translation := (/Verse.org/SpatialMath:)vector3{},
        Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(ZoneCharacterRotation),
        Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}
    })

    MaybePropAsset := GetBrainrotPropAsset(Character.Name, Collection.Collection)

    if (not MaybePropAsset?):
        CharacterEntity := Character.Entity{}
        if (CharacterMesh := CharacterEntity.GetComponent[mesh_component]):
            Mat := MakeMaterialFromCharacter(Character.Name)
            SetCharacterMaterial(CharacterMesh, Mat)
            UpdateMaterialFromCollection(CharacterMesh, Collection.Collection)

        if (VisualFX := CollectionToVFX(Collection.Collection, CharacterEntity)?):
            ParentEntity.AddComponents(array{VisualFX})

        ParentEntity.AddEntities(array{CharacterEntity})
        CharLocal := CharacterEntity.GetLocalTransform()
        CharacterEntity.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := CharLocal.Translation, Rotation := CharLocal.Rotation, Scale := ZoneCharacterScale})

    Sleep(0.0)

    NewInstanceID := GetNextInstanceID()
    FinalTraits : []etrait = if (Entry.Traits.Length > 0) then Entry.Traits else RollSpawnTraits()
    SpawnedCharacter := MakeInventoryCharacter(Character, Collection, Level, ParentEntity, NewInstanceID, Volume.Index, Entry.GridCellIndex, ?Traits := FinalTraits)
    CharacterData := character_component{Entity := ParentEntity, Character := SpawnedCharacter, TimeLeft := TimeLeft, GridCellIndex := Entry.GridCellIndex, IsVIPSlot := Volume.IsVIPSpawnSlot(Entry.GridCellIndex)}
    ParentEntity.AddComponents(array{CharacterData})
    AttachTraitAura(ParentEntity, SpawnedCharacter.Traits)
    if (TM := GetTraitManager()?):
        for (T : FinalTraits):
            TM.PlayTraitVfx(T, ParentEntity)

    InteractableEntity :=Entities.EP_Basic_Interactable{}
    if (InteractComp := InteractableEntity.GetComponent[custom_interactable_component]):
        Msg := CreateMessage("Pick up character")
        set InteractComp.ToCall = option{CharacterData.OnCharacterInteract}
        set InteractComp.InteractTxt = option{Msg}
        set InteractComp.AllowWhileCarrying = true
    ParentEntity.AddEntities(array{InteractableEntity})

    Sleep(0.0)

    TimeSeconds := if (R := Round[TimeLeft]) then R else 60
    BuildBrainrotLabel(ParentEntity, Character, SpawnedCharacter, CharacterData, "[icon6]{TimeSeconds}s")

    if (PropAsset := MaybePropAsset?):
        PropAnchor := entity{}
        PropAnchor.SetLocalTransform((/Verse.org/SpatialMath:)transform{Translation := GetBrainrotPropPivotFor(Character.Name), Rotation := (/Verse.org/SpatialMath:)MakeRotationFromYawPitchRollDegrees(GetBrainrotPropYaw(), 0.0, 0.0), Scale := (/Verse.org/SpatialMath:)vector3{Forward := 1.0, Left := 1.0, Up := 1.0}})
        ParentEntity.AddEntities(array{PropAnchor})
        PropWT := PropAnchor.GetGlobalTransform()
        PropZoneScale := ScalePropBase(ZoneCharacterScale, GetBrainrotPropScale(Character.Name))
        PropTransform := (/Verse.org/SpatialMath:)transform{Translation := PropWT.Translation, Rotation := PropWT.Rotation, Scale := PropZoneScale}
        SpawnResult := SpawnProp(PropAsset, SceneGraphTransformToDevice(PropTransform))
        if (P := SpawnResult(0)?):
            set CharacterData.CharacterProp = option{P}

    if (Entry.GridCellIndex >= 0):
        EvictSlotOccupant(Volume, Entry.GridCellIndex, ParentEntity)
        if (set Volume.SpawnSlots[Entry.GridCellIndex] = option{ParentEntity}) {}
    set Volume.StoredCharacters += array{ParentEntity}

ProcessSpawnEntry(Entry : pending_spawn_entry):void =
    Level := if (Entry.Level >= 0) then Entry.Level else 1
    SpawnCharacterWithTime(Entry.Character, Entry.Collection, Entry.SpawnPointEntity, Entry.SimEntity, Entry.Volume, Entry.TimeLeft, Level, Entry.GridCellIndex)

EvictSlotOccupant(Volume : custom_volume, GridCellIndex : int, NewEntity : entity):void =
    if (GridCellIndex >= 0):
        if (Existing := Volume.SpawnSlots[GridCellIndex]?, Existing <> NewEntity):
            if (CharComp := Existing.GetComponent[character_component]):
                CharComp.DisposeProp()
                if (H := CharComp.LabelHandle?):
                    CharComp.TextMgr.Release(H)
                set CharComp.LabelHandle = false
                if (TH := CharComp.TraitIconHandle?):
                    CharComp.TextMgr.Release(TH)
                set CharComp.TraitIconHandle = false
            Existing.RemoveFromParent()
            var Kept : []entity = array{}
            for (E : Volume.StoredCharacters, E <> Existing):
                set Kept += array{E}
            set Volume.StoredCharacters = Kept

CleanupLoop()<suspends>:void =
    CleanupBatchSize : int = 10
    CompactThreshold : int = 64

    loop:

        Queue := GetPendingCleanUp()
        var ReadIdx : int = 0
        if (Existing := CleanupReadIndex[GetSession()]):
            set ReadIdx = Existing

        QueueLen := Queue.Length
        var Processed : int = 0

        loop:
            if (Processed >= CleanupBatchSize):
                break
            if (ReadIdx >= QueueLen):
                break
            if (Entry := Queue[ReadIdx]):
                CleanupEntity(Entry.Entity)
                set ReadIdx += 1
                set Processed += 1
            else:
                set ReadIdx += 1

        if (set CleanupReadIndex[GetSession()] = ReadIdx) {}

        if (ReadIdx >= CompactThreshold):
            var Remaining : []cleanup_entry = array{}
            for (I := ReadIdx..QueueLen - 1):
                if (Q := Queue[I]):
                    set Remaining += array{Q}
            if (set PendingCleanUp[GetSession()] = Remaining) {}
            if (set CleanupReadIndex[GetSession()] = 0) {}

        if (ReadIdx >= QueueLen):
            Sleep(1.0)
        else:
            Sleep(0.0)

QueueCleanup(Target : entity, IsCharacter : logic):void =
    if. set PendingCleanUp[GetSession()] += array{
        cleanup_entry{
            Entity := Target,
            IsCharacter := IsCharacter
        }
    }

CleanupEntity(Target : entity):void =
    if (CharComp := Target.GetComponent[character_component]):
        CharComp.DisposeProp()
        if (H := CharComp.LabelHandle?):
            CharComp.TextMgr.Release(H)
        set CharComp.LabelHandle = false
        if (TH := CharComp.TraitIconHandle?):
            CharComp.TextMgr.Release(TH)
        set CharComp.TraitIconHandle = false

    Target.RemoveFromParent()

MakeInventoryCharacter<public>(BaseCharacter : each_character, Collection : each_collection, Level : int, CharacterEntity : entity, NewInstanceID : int, VolumeIndex : int, GridCellIdx : int, ?Traits : []etrait = array{}):inventory_character=
    ClampedLevel := if (Level > MaxCharacterLevel) then MaxCharacterLevel else Level
    inventory_character:
        Name := BaseCharacter.Name
        InstanceID := NewInstanceID
        Texture := BaseCharacter.Texture
        Entity := BaseCharacter.Entity
        Height := BaseCharacter.Height
        MoneyPerSecond := CalculateMoneyPerSecond(BaseCharacter.MoneyPerSecond, Collection.Multiplier, ClampedLevel)
        Rarity := BaseCharacter.Rarity
        Level := ClampedLevel
        SpawnedEntity := CharacterEntity
        Collection := Collection
        VolumeIndex := VolumeIndex
        GridCellIndex := GridCellIdx
        IsLuckyRot := BaseCharacter.IsLuckyRot
        Traits := Traits

GetVolume(Integer : int)<transacts><decides>:custom_volume=
    return VolumeMap[GetSession()][Integer]

GetNextInstanceID<public>()<transacts>:int=
    if:
        CurrentID := NextInstanceID[GetSession()]
        set NextInstanceID[GetSession()] = CurrentID + 1
    then:
        return CurrentID
    else:
        if. set NextInstanceID[GetSession()] = 1
        0

ToLuckyBlockTexture<public>(Rarity : character_rarity)<transacts>:texture=
    case(Rarity):
        character_rarity.Common =>  Textures.Icons.Lucky_Block_Rainbow_Outline_256
        character_rarity.Rare => Textures.Icons.Lucky_Block_Rainbow_Outline_256
        character_rarity.Epic => Textures.Icons.Lucky_Block_Rainbow_Outline_256
        character_rarity.Legendary => Textures.Icons.Lucky_Block_Rainbow_Outline_256
        character_rarity.Mythic => Textures.Icons.Lucky_Block_Rainbow_Outline_256
        character_rarity.Cosmic => Textures.Icons.Lucky_Block_Purple_Outline_256
        character_rarity.Secret => Textures.Icons.Lucky_Block_Rainbow_Outline_256
        character_rarity.Celestial => Textures.Icons.Lucky_Block_Pink_Outline_256
        character_rarity.Divine => Textures.Icons.Lucky_Block_Yellow_Outline_256
        character_rarity.OG => Textures.Icons.Lucky_Block_Yellow_Outline_256
        character_rarity.Goat => Textures.Icons.Lucky_Block_Yellow_Outline_256

ToLuckyRotTexture<public>(Rarity : character_rarity)<transacts>:texture =
    case (Rarity):
        character_rarity.Secret    => Capo.BrainrotsIcons.SecretRot
        character_rarity.Celestial => Capo.BrainrotsIcons.PrimeRot
        character_rarity.OG        => Capo.BrainrotsIcons.OGRot
        character_rarity.Goat      => Capo.BrainrotsIcons.GoatRot
        _                          => ToLuckyBlockTexture(Rarity)

RarityToLuckyRotName<public>(Rarity : character_rarity)<transacts>:string =
    case (Rarity):
        character_rarity.Secret    => "Secret Rot"
        character_rarity.Celestial => "Prime Rot"
        character_rarity.OG        => "OG Rot"
        character_rarity.Goat      => "GOAT Rot"
        _                          => ""

ToString<public>(Rarity : character_rarity)<writes>:string=
    case(Rarity):
        character_rarity.Common => "Common"
        character_rarity.Rare => "Rare"
        character_rarity.Epic => "Epic"
        character_rarity.Legendary => "Legendary"
        character_rarity.Mythic => "Mythic"
        character_rarity.Cosmic => "Elite"
        character_rarity.Secret => "Secret"
        character_rarity.Celestial => "Prime"
        character_rarity.Divine => "Divine"
        character_rarity.OG => "OG"
        character_rarity.Goat => "GOAT"

IntToRarity<public>(Integer : int)<transacts>:character_rarity=
    case(Integer):
        0 => character_rarity.Common
        1 => character_rarity.Rare
        2 => character_rarity.Epic
        3 => character_rarity.Legendary
        4 => character_rarity.Mythic
        5 => character_rarity.Cosmic
        6 => character_rarity.Secret
        7 => character_rarity.Celestial
        8 => character_rarity.Divine
        9 => character_rarity.OG
        10 => character_rarity.Goat
        _=> character_rarity.Common

RarityToInt<public>(Rarity : character_rarity)<transacts>:int=
    case(Rarity):
        character_rarity.Common => 0
        character_rarity.Rare => 1
        character_rarity.Epic => 2
        character_rarity.Legendary => 3
        character_rarity.Mythic => 4
        character_rarity.Cosmic => 5
        character_rarity.Secret => 6
        character_rarity.Celestial => 7
        character_rarity.Divine => 8
        character_rarity.OG => 9
        character_rarity.Goat => 10

RarityEffectRow<public>(Rarity : character_rarity)<transacts>:string=
    if (RarityToInt(Rarity) >= 5):
        "<3>{ToString(Rarity)}</>"
    else:
        ToString(Rarity)

ToString<public>(Collection : ecollection2)<writes>:string=
    case(Collection):
        ecollection2.Default => "Normal"
        ecollection2.Gold => "Gold"
        ecollection2.Diamond => "Diamond"
        ecollection2.Rainbow => "Rainbow"
        ecollection2.BlackWhite => "Black-White"
        ecollection2.Redmoon => "Redmoon"
        ecollection2.Tokyo => "Tokyo"
        ecollection2.Lava => "Lava"

ToColor<public>(Rarity : character_rarity)<transacts>:color=
    case(Rarity):
        character_rarity.Common => color{R:= 0.119405, G := 0.926000, B := 0.000000}
        character_rarity.Rare => color{R:= 0.105237, G := 0.535642, B := 1.000000}
        character_rarity.Epic => color{R:= 0.639216, G := 0.207843, B := 0.933333}
        character_rarity.Legendary => color{R:= 1.000000, G := 0.500000, B := 0.000000}
        character_rarity.Mythic => color{R:= 1.000000, G := 0.027211, B := 0.000000}
        character_rarity.Cosmic => color{R:= 0.000000, G := 1.000000, B := 0.000000}
        character_rarity.Secret => color{R:= 1.000000, G := 1.000000, B := 1.000000}
        character_rarity.Celestial => color{R:= 0.000000, G := 0.400000, B := 1.000000}
        character_rarity.Divine => color{R:= 1.000000, G := 0.400000, B := 0.000000}
        character_rarity.OG => color{R:= 1.000000, G := 1.000000, B := 0.000000}
        character_rarity.Goat => color{R:= 0.000000, G := 0.400000, B := 1.000000}

ToColor2<public>(Rarity : character_rarity)<transacts>:color=
    case(Rarity):
        character_rarity.Cosmic    => color{R:= 0.000000, G := 0.000000, B := 0.000000}
        character_rarity.Secret    => color{R:= 1.000000, G := 1.000000, B := 1.000000}
        character_rarity.Celestial => color{R:= 0.000000, G := 0.000000, B := 0.000000}
        character_rarity.OG        => color{R:= 1.000000, G := 0.100000, B := 0.000000}
        character_rarity.Goat      => color{R:= 1.000000, G := 1.000000, B := 1.000000}
        _ => ToColor(Rarity)

ToColor<public>(Collection : ecollection2)<transacts>:color=
    case(Collection):
        ecollection2.Default => color{R:= 1.000000, G := 1.000000, B := 1.000000}
        ecollection2.Gold => color{R:= 1.000000, G := 0.843137, B := 0.000000}
        ecollection2.Diamond => color{R:= 0.000000, G := 1.000000, B := 1.000000}
        ecollection2.Rainbow => color{R:= 1.000000, G := 0.000000, B := 1.000000}
        ecollection2.BlackWhite => color{R:= 1.000000, G := 1.000000, B := 1.000000}
        ecollection2.Redmoon => color{R:= 0.280000, G := 0.000000, B := 0.000000}
        ecollection2.Tokyo => color{R:= 1.000000, G := 0.368000, B := 0.879000}
        ecollection2.Lava => color{R:= 1.000000, G := 0.250000, B := 0.000000}

ToCollectionTextColor<public>(Col : ecollection2)<transacts>:color =
    if (Col = ecollection2.Redmoon):
        color{R := 1.000000, G := 0.000000, B := 0.000000}
    else:
        ToColor(Col)

GetRandomRarity(Rarities : []character_rarity)<transacts>:?character_rarity=
    var TotalWeight : float = 0.0
    for (Rarity : Rarities):
        if (RarityData := GetCharacterMap()[Rarity]):
            set TotalWeight += RarityData.Weight
    RandomValue := GetRandomFloat(0.0, TotalWeight)
    var CurrentWeight : float = 0.0

    for (Rarity : Rarities):
        if (RarityData := GetCharacterMap()[Rarity]):
            set CurrentWeight += RarityData.Weight
            if (RandomValue <= CurrentWeight):
                return option{Rarity}

    return false

FindZoneForRarity<public>(TargetRarity : character_rarity)<transacts>:?custom_volume=
    if (Volumes := VolumeMap[GetSession()]):
        var ValidZones : []custom_volume = array{}
        for (Idx -> Volume : Volumes):
            var Weight : float = 0.0
            case (TargetRarity):
                character_rarity.Goat =>
                    if (Volume.Index = 16 or Volume.Index = 17):
                        set Weight = 100.0
                _ =>
                    if (W := GetNormalWeightsForZone(Volume.Index)?):
                        set Weight = case (TargetRarity):
                            character_rarity.Common    => W.Common
                            character_rarity.Rare      => W.Rare
                            character_rarity.Epic      => W.Epic
                            character_rarity.Legendary => W.Legendary
                            character_rarity.Mythic    => W.Mythic
                            character_rarity.Cosmic    => W.Cosmic
                            character_rarity.Secret    => W.Secret
                            character_rarity.Celestial => W.Celestial
                            character_rarity.Divine    => 0.0
                            character_rarity.OG        => W.OG
                            character_rarity.Goat      => W.Goat
            if (Weight > 0.0):
                set ValidZones += array{Volume}
        if:
            ValidZones.Length > 0
            RandomIndex := GetRandomInt(0, ValidZones.Length - 1)
            SelectedZone := ValidZones[RandomIndex]
        then:
            return option{SelectedZone}
    false

FindGuaranteedZone<public>(ZoneIndex : int, TargetRarity : character_rarity)<transacts>:?custom_volume =
    if (ZoneIndex < 0):
        return FindZoneForRarity(TargetRarity)
    if (Volumes := VolumeMap[GetSession()]):
        for (Idx -> Volume : Volumes, Volume.Index = ZoneIndex):
            return option{Volume}
    false

PickGuaranteedSpawnSlot(Zone : custom_volume)<transacts>:?int =
    var Pool : []int = array{}
    for (I := 0..Zone.SpawnPoints.Length - 1, not Zone.IsVIPSpawnSlot(I)?, not Zone.SlotGuaranteed(I)?):
        set Pool += array{I}
    if (Pool.Length <= 0):
        for (I := 0..Zone.SpawnPoints.Length - 1, not Zone.SlotGuaranteed(I)?):
            set Pool += array{I}
    if (Pool.Length <= 0):
        return false
    if (Chosen := Pool[GetRandomInt(0, Pool.Length - 1)]):
        return option{Chosen}
    false

AddGuaranteedSpawnToZone<public>(Entry : guaranteed_spawn_entry):void=
    var TargetRarity : character_rarity = Entry.Rarity
    var NamedCharacter : ?each_character = false
    if (CharName := Entry.CharacterName?, Character := GetCharacterByName(CharName)?):
        set TargetRarity = Character.Rarity
        set NamedCharacter = option{Character}
    CharacterOpt : ?each_character = if (NC := NamedCharacter?) then option{NC} else GetRandomCharacterFromRarity(TargetRarity)
    if:
        Zone := FindGuaranteedZone(Entry.ZoneIndex, TargetRarity)?
        ZoneSimEntity := Zone.SimEntity?
        FoundCharacter := CharacterOpt?
        FoundCollection := Zone.GetZoneEffectiveCollection()?
        Zone.SpawnPoints.Length > 0
        SlotIdx := PickGuaranteedSpawnSlot(Zone)?
        ChosenProp := Zone.SpawnPoints[SlotIdx]
    then:
        Level := if (Entry.Level > 0) then Entry.Level else 1
        Zone.MarkGuaranteed(SlotIdx)
        QueueSpawn(FoundCharacter, FoundCollection, ChosenProp, ZoneSimEntity, Zone, Entry.TimeLeft, Level, SlotIdx, ?Traits := Entry.Traits)

ListenForForcedSpawns()<suspends>:void =
    loop:
        Req := GetEvent().ForceGuaranteedSpawnEvent.Await()
        NameOpt : ?string = if (Req.CharacterName = "") then false else option{Req.CharacterName}
        Entry := guaranteed_spawn_entry{ CharacterName := NameOpt, TimeLeft := Req.Lifetime, Level := Req.Level, ZoneIndex := Req.ZoneIndex, Traits := if (Req.TraitInt = 0) then array{} else array{IntToTrait(Req.TraitInt)} }
        AddGuaranteedSpawnToZone(Entry)

HandlePlayerCaught<public>(Target : agent)<suspends>:void =
    if (AgentData := GetAgentData[Target], not AgentData.IsBeingCaught?):
        if (FortChar := Target.GetFortCharacter[]):
            FortChar.ReleaseFromStasis()
        return
    if:
        P := player[Target]
        PlayerUI := GetPlayerUI[P]
    then:
        RespawnUI := WBP.ProgressBar.ProgressBar1:
            ProgressText := CreateMessage("Caught!")
            ProgressFloat := 1.0
            ProgressMaterial := ProgressBarWall1{Progress := 1.0}
            Price := CreateMessage("{RespawnVBucksCost}")
        PlayerUI.AddWidget(RespawnUI, player_ui_slot{InputMode := ui_input_mode.All})
        PlayerUI.SetFocus(RespawnUI)

        var MaybeJailProp : ?creative_prop = false
        if:
            CaughtFortChar := Target.GetFortCharacter[]
            CaughtEntity := CaughtFortChar.GetEntity[]
            JailAsset := SharedJailProp[GetSession()]
        then:
            JailXform := (/Verse.org/SpatialMath:)transform{Translation := CaughtEntity.GetGlobalTransform().Translation + (/Verse.org/SpatialMath:)vector3{Forward := 0.0, Left := 0.0, Up := -30.0}}
            JailSpawn := SpawnProp(JailAsset, SceneGraphTransformToDevice(JailXform))
            set MaybeJailProp = JailSpawn(0)

        var Paid : logic = false
        var Interrupted : logic = false
        var Purchasing : logic = false
        race:
            block:
                var Remaining : float = 10.0
                loop:
                    if (Remaining <= 0.0):
                        break
                    if (not Purchasing?):
                        Ratio := Remaining / 10.0
                        set RespawnUI.ProgressMaterial = ProgressBarWall1{Progress := Ratio}
                        set RespawnUI.ProgressFloat = Ratio
                        set Remaining -= 0.1
                    Sleep(0.1)
            block:
                loop:
                    RespawnUI.RespawnVbucks.Await()
                    set Purchasing = true
                    PurchaseResult := BuyOffer(P, ExampleOffers.respawn{})
                    if (PurchaseResult?):
                        ConsumeEntitlement(P, Entitlements.respawn, ?Count := 1)
                        GetEvent().AudioEvents.SuccessAudioEvent.Signal(Target)
                        set Paid = true
                        break
                    set Purchasing = false
            block:
                RespawnUI.NormalVbucks.Await()
            block:
                loop:
                    if (AgentData := GetAgentData[Target]):
                        if (not AgentData.IsCarryingCharacter[]):
                            set Interrupted = true
                            break
                    else:
                        set Interrupted = true
                        break
                    Sleep(0.1)

        PlayerUI.RemoveWidget(RespawnUI)
        if (JailToRemove := MaybeJailProp?):
            JailToRemove.Dispose()
        if (ResolvedData := GetAgentData[Target]):
            set ResolvedData.IsBeingCaught = false
        if (FortChar := Target.GetFortCharacter[]):
            FortChar.ReleaseFromStasis()

        if (Paid?):
            return
        if (Interrupted?):
            RevertTutorialToPickup(Target)
            return
        DropCharacter(Target)
        RevertTutorialToPickup(Target, ?BuildArrow := false)
        if (FortChar := Target.GetFortCharacter[]):
            FortChar.Damage(99999.0)
    else:
        if (ResolvedData := GetAgentData[Target]):
            set ResolvedData.IsBeingCaught = false
        if (FortChar := Target.GetFortCharacter[]):
            FortChar.ReleaseFromStasis()
        DropCharacter(Target)
        RevertTutorialToPickup(Target, ?BuildArrow := false)
        if (FortChar := Target.GetFortCharacter[]):
            FortChar.Damage(99999.0)

DropCharacter<public>(Agent : agent):void=
    if:
        FortChar := Agent.GetFortCharacter[]
        FortEntity := FortChar.GetEntity[]
        SimEntity := FortEntity.GetSimulationEntity[]
        AgentData := GetAgentData[Agent]
        AgentData.IsCarryingCharacter[]
        var Translation : (/Verse.org/SpatialMath:)vector3 = FromTransform(FortChar.GetTransform()).Translation
        Volumes := VolumeMap[GetSession()]
    then:
        if (AgentData.CarryCharacterList.Length > 0):
            for (Char : AgentData.CarryCharacterList):
                Char.SpawnedEntity.RemoveFromParent()
                if:
                    OriginalVolume := Volumes[Char.VolumeIndex]
                    ZoneSimEntity := OriginalVolume.SimEntity?
                    CharacterDef := GetCharacterByName(Char.Name)?
                    OriginalVolume.SpawnPoints.Length > 0
                then:
                    CellIdx := Char.GridCellIndex
                    if (CellIdx >= 0, OriginalPoint := OriginalVolume.SpawnPoints[CellIdx]):
                        QueueSpawn(CharacterDef, Char.Collection, OriginalPoint, ZoneSimEntity, OriginalVolume, Char.PickedUpTimeLeft, Char.Level, CellIdx)
                    else:
                        RandomPropIdx := GetRandomInt(0, OriginalVolume.SpawnPoints.Length - 1)
                        if (RandomPoint := OriginalVolume.SpawnPoints[RandomPropIdx]):
                            QueueSpawn(CharacterDef, Char.Collection, RandomPoint, ZoneSimEntity, OriginalVolume, Char.PickedUpTimeLeft, Char.Level, RandomPropIdx)

            set AgentData.CarryCharacterList = array{}
            HideDropWidget(Agent)
            if (CurrentSlot := AgentData.GetCurrentHoldingHotbarSlot()?, not CurrentSlot.IsEmpty[]):
                CurrentSlot.MakeHoldingHotbarSlot(Agent)

RequeueCarriedSlotsForLeave<public>(AgentData : agent_data):void=
    Volumes := VolumeMap[GetSession()] or map{}
    for (Char : AgentData.CarryCharacterList):
        Char.SpawnedEntity.RemoveFromParent()
        if:
            OriginalVolume := Volumes[Char.VolumeIndex]
            ZoneSimEntity := OriginalVolume.SimEntity?
            CharacterDef := GetCharacterByName(Char.Name)?
            OriginalVolume.SpawnPoints.Length > 0
        then:
            CellIdx := Char.GridCellIndex
            if (CellIdx >= 0, OriginalPoint := OriginalVolume.SpawnPoints[CellIdx]):
                QueueSpawn(CharacterDef, Char.Collection, OriginalPoint, ZoneSimEntity, OriginalVolume, Char.PickedUpTimeLeft, Char.Level, CellIdx)
            else:
                RandomPropIdx := GetRandomInt(0, OriginalVolume.SpawnPoints.Length - 1)
                if (RandomPoint := OriginalVolume.SpawnPoints[RandomPropIdx]):
                    QueueSpawn(CharacterDef, Char.Collection, RandomPoint, ZoneSimEntity, OriginalVolume, Char.PickedUpTimeLeft, Char.Level, RandomPropIdx)
    set AgentData.CarryCharacterList = array{}

ShowDropWidget<public>(Agent : agent):void=
    if:
        P := player[Agent]
        PlayerUI := GetPlayerUI[P]
        AgentData := GetAgentData[Agent]
        not AgentData.UserInterface.DropCharWidget?
    then:
        DropWidget := WBP_Drop{}
        set AgentData.UserInterface.DropCharWidget = option{DropWidget}
        PlayerUI.AddWidget(DropWidget, player_ui_slot{InputMode := ui_input_mode.None})

HideDropWidget<public>(Agent : agent):void=
    if:
        P := player[Agent]
        PlayerUI := GetPlayerUI[P]
        AgentData := GetAgentData[Agent]
        Widget := AgentData.UserInterface.DropCharWidget?
    then:
        PlayerUI.RemoveWidget(Widget)
        set AgentData.UserInterface.DropCharWidget = false
