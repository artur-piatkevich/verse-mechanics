using { /UnrealEngine.com/Temporary/UI }
using { /Verse.org/Simulation }
using { /Verse.org/Assets }
using { /Verse.org/Colors }
using { /Verse.org/Random }
using { /Verse.org/SceneGraph }
using { Helper }
using { GameCharacters }
using. GameCharacters
using. GameCharacters.Collections
using. Components
using. AgentManager
using. AgentManager.AgentUtility
using { Manager }
using. Manager.Hotbar
using { /Fortnite.com/Marketplace }
using. Manager.EntitlementFolder
using { EventManager }
using { Materials.RarityFrame }
using { Persistence }

FUSE_REQUIRED_INPUTS<public> : int = 5
FUSE_INV_PER_PAGE<public> : int = 6
FUSE_UPGRADE_BONUS : float = 0.45
FUSE_TIER_FALLOFF : float = 0.04
FUSE_CHAR_SPREAD : float = 0.30
FUSE_GOAT_WEIGHT_EXP : float = 1.0

FUSE_MIN_DURATION_SECONDS<public> : float = 600.0
FUSE_MAX_DURATION_SECONDS<public> : float = 10800.0
FUSE_MIN_INPUT_LADDER_INDEX<public> : int = 2

FUSE_MAX_OUTCOME_LADDER_INDEX<public> : int = 9

FUSE_SKIP_VBUCKS<public> : int = 250

RarityToLadderIndex<public>(R : character_rarity)<transacts>:int =
    case (R):
        character_rarity.Common => 0
        character_rarity.Rare => 1
        character_rarity.Epic => 2
        character_rarity.Legendary => 3
        character_rarity.Mythic => 4
        character_rarity.Cosmic => 5
        character_rarity.Secret => 6
        character_rarity.Celestial => 7
        character_rarity.Divine => 7
        character_rarity.OG => 8
        character_rarity.Goat => 9

LadderIndexToRarity<public>(I : int)<transacts>:character_rarity =
    case (I):
        0 => character_rarity.Common
        1 => character_rarity.Rare
        2 => character_rarity.Epic
        3 => character_rarity.Legendary
        4 => character_rarity.Mythic
        5 => character_rarity.Cosmic
        6 => character_rarity.Secret
        7 => character_rarity.Celestial
        8 => character_rarity.OG
        9 => character_rarity.Goat
        _ => character_rarity.Common

fuse_rarity_outcome<public> := class:
    Rarity<public> : character_rarity
    Probability<public> : float
    RepChar<public> : each_character

fuse_collection_weight<public> := class:
    Collection<public> : each_collection
    Weight<public> : float

FuseClampInt(V : int, Lo : int, Hi : int)<computes>:int =
    if (V < Lo) then Lo else if (V > Hi) then Hi else V

FuseFAbs(V : float)<computes>:float =
    if (V < 0.0) then -V else V

FuseMaxPage(Count : int):int =
    if (Count <= 0):
        0
    else if (Q := Quotient[Count - 1, FUSE_INV_PER_PAGE]):
        Q
    else:
        0

FuseTierChars(R : character_rarity)<transacts>:[]each_character =
    if (RarityData := GetCharacterMap()[R]):
        for (C : RarityData.AllCharacters, not C.IsLuckyRot?):
            C
    else:
        array{}

FuseCharPowerAt(LIdx : int, Rank : int, TierSize : int)<transacts>:float =
    Frac := if (TierSize > 0) then (Rank * 1.0) / (TierSize * 1.0) else 0.0
    (LIdx * 1.0) + Frac

FuseInputPower(C : inventory_character)<transacts>:float =
    LIdx := RarityToLadderIndex(C.Rarity)
    Tier := FuseTierChars(C.Rarity)
    var Rank : int = 0
    for (I -> RC : Tier):
        if (RC.Name = C.Name):
            set Rank = I
    FuseCharPowerAt(LIdx, Rank, Tier.Length)

FuseCharRollWeight(Rar : character_rarity, T : int, Rank : int, C : each_character, TierSize : int, Level : float)<transacts>:float =
    if (Rar = character_rarity.Goat):
        Pow(C.Weight, FUSE_GOAT_WEIGHT_EXP)
    else:
        Pow(FUSE_CHAR_SPREAD, FuseFAbs(FuseCharPowerAt(T, Rank, TierSize) - Level))

FuseSortOutcomesDesc(Outcomes : []fuse_rarity_outcome)<transacts>:[]fuse_rarity_outcome =
    var Remaining : []fuse_rarity_outcome = Outcomes
    var Sorted : []fuse_rarity_outcome = array{}
    for (Iter := 0..Outcomes.Length - 1):
        if (Remaining.Length > 0):
            var BestIdx : int = 0
            var BestP : float = -1.0
            for (I -> O : Remaining):
                if (O.Probability > BestP):
                    set BestP = O.Probability
                    set BestIdx = I
            if (Best := Remaining[BestIdx]):
                set Sorted += array{Best}
                if (NewRem := Remaining.RemoveElement[BestIdx]):
                    set Remaining = NewRem
    Sorted

FuseGroupByRarity(Outcomes : []fuse_rarity_outcome)<transacts>:[]fuse_rarity_outcome =
    var Rarities : []character_rarity = array{}
    for (O : Outcomes):
        var Seen : logic = false
        for (R : Rarities):
            if (R = O.Rarity) { set Seen = true }
        if (not Seen?):
            set Rarities += array{O.Rarity}
    var Result : []fuse_rarity_outcome = array{}
    for (Rar : Rarities):
        var Sum : float = 0.0
        var Rep : ?each_character = false
        for (O : Outcomes, O.Rarity = Rar):
            set Sum += O.Probability
            if (not Rep?):
                set Rep = option{O.RepChar}
        if (RepC := Rep?):
            set Result += array{fuse_rarity_outcome{Rarity := Rar, Probability := Sum, RepChar := RepC}}
    FuseSortOutcomesDesc(Result)

ComputeRarityOutcomes<public>(Inputs : []inventory_character)<transacts>:[]fuse_rarity_outcome =
    if (Inputs.Length > 0):
        var PowerSum : float = 0.0
        var MinLadder : int = FUSE_MAX_OUTCOME_LADDER_INDEX
        var MaxLadder : int = 0
        for (C : Inputs):
            set PowerSum += FuseInputPower(C)
            L := RarityToLadderIndex(C.Rarity)
            if (L < MinLadder) { set MinLadder = L }
            if (L > MaxLadder) { set MaxLadder = L }
        Level := PowerSum / (Inputs.Length * 1.0) + FUSE_UPGRADE_BONUS
        Lo := FuseClampInt(MinLadder - 1, FUSE_MIN_INPUT_LADDER_INDEX, FUSE_MAX_OUTCOME_LADDER_INDEX)
        Hi := FuseClampInt(MaxLadder + 1, FUSE_MIN_INPUT_LADDER_INDEX, FUSE_MAX_OUTCOME_LADDER_INDEX)
        var TierTotal : float = 0.0
        for (T := Lo..Hi):
            set TierTotal += Pow(FUSE_TIER_FALLOFF, FuseFAbs((T * 1.0 + 0.5) - Level))
        var Raw : []fuse_rarity_outcome = array{}
        if (TierTotal > 0.0):
            for (T := Lo..Hi):
                Rar := LadderIndexToRarity(T)
                Tier := FuseTierChars(Rar)
                S := Tier.Length
                if (S > 0):
                    TierP := Pow(FUSE_TIER_FALLOFF, FuseFAbs((T * 1.0 + 0.5) - Level)) / TierTotal
                    # Split the tier probability across its characters so a larger roster gets no extra weight.
                    var CharTotal : float = 0.0
                    for (I -> C : Tier):
                        set CharTotal += FuseCharRollWeight(Rar, T, I, C, S, Level)
                    if (CharTotal > 0.0):
                        for (I -> C : Tier):
                            CW := FuseCharRollWeight(Rar, T, I, C, S, Level)
                            set Raw += array{fuse_rarity_outcome{Rarity := Rar, Probability := TierP * CW / CharTotal, RepChar := C}}
        FuseSortOutcomesDesc(Raw)
    else:
        array{}

FuseDisplayOutcomes(Inputs : []inventory_character)<transacts>:[]fuse_rarity_outcome =
    Individual := ComputeRarityOutcomes(Inputs)
    Buckets := FuseGroupByRarity(Individual)
    if (Buckets.Length >= 4):
        for (I := 0..3, B := Buckets[I]) { B }
    else if (Dom := Buckets[0]):
        DomRar := Dom.Rarity
        var Others : []fuse_rarity_outcome = array{}
        for (I -> B : Buckets, I > 0):
            set Others += array{B}
        var DomChars : []fuse_rarity_outcome = array{}
        for (O : Individual, O.Rarity = DomRar):
            set DomChars += array{O}
        DomSlots := 4 - Others.Length
        var Result : []fuse_rarity_outcome = array{}
        var Shown : float = 0.0
        for (I := 0..(DomSlots - 2), C := DomChars[I]):
            set Result += array{C}
            set Shown += C.Probability
        if (RestRep := DomChars[DomSlots - 1]):
            set Result += array{fuse_rarity_outcome{Rarity := DomRar, Probability := Dom.Probability - Shown, RepChar := RestRep.RepChar}}
        for (B : Others):
            set Result += array{B}
        FuseSortOutcomesDesc(Result)
    else:
        Buckets

ComputeCollectionWeights<public>(Inputs : []inventory_character)<transacts>:[]fuse_collection_weight =
    var Result : []fuse_collection_weight = array{}
    for (Col : GetCollectionArray()):
        var Count : int = 0
        for (C : Inputs):
            if (C.Collection.Collection = Col.Collection):
                set Count += 1
        if (Count > 0):
            set Result += array{fuse_collection_weight{Collection := Col, Weight := Count * 1.0}}
    Result

FuseLuckStrength : float = 0.2
FuseLuckMinExp : float = 0.3
FuseLuckExponent(LuckMult : float)<transacts>:float =
    if (LuckMult > 1.0):
        Max(1.0 / (1.0 + (LuckMult - 1.0) * FuseLuckStrength), FuseLuckMinExp)
    else:
        1.0

RollRarityOutcome<public>(Outcomes : []fuse_rarity_outcome)<transacts>:?fuse_rarity_outcome =
    LuckExp := FuseLuckExponent(GetEventFuseLuckMult())
    var Total : float = 0.0
    for (O : Outcomes):
        set Total += Pow(O.Probability, LuckExp)
    if (Total > 0.0):
        Roll := GetRandomFloat(0.0, Total)
        var Acc : float = 0.0
        for (O : Outcomes):
            set Acc += Pow(O.Probability, LuckExp)
            if (Roll <= Acc):
                return option{O}
    if (Last := Outcomes[Outcomes.Length - 1]) then option{Last} else false

RollCollection<public>(Weights : []fuse_collection_weight)<transacts>:?each_collection =
    var Total : float = 0.0
    for (W : Weights):
        set Total += W.Weight
    if (Total > 0.0):
        Roll := GetRandomFloat(0.0, Total)
        var Acc : float = 0.0
        for (W : Weights):
            set Acc += W.Weight
            if (Roll <= Acc):
                return option{W.Collection}
    GetDefaultCollection()

RollFuseTraits<public>(Inputs : []inventory_character)<transacts>:[]etrait =
    N := Inputs.Length
    var Result : []etrait = array{}
    if (N > 0):
        for (Tr : GetAllTraits()):
            var Count : int = 0
            for (C : Inputs):
                if (TraitListHas(C.Traits, Tr.Id)?):
                    set Count += 1
            if (Count > 0, GetRandomFloat(0.0, N * 1.0) <= Count * 1.0):
                set Result += array{Tr.Id}
    Result

FuseSplitName(Name : string)<transacts>:tuple(string, string) =
    var SpaceIdx : ?int = false
    for (I -> C : Name):
        if (not SpaceIdx?, C = ' '):
            set SpaceIdx = option{I}
    if:
        Idx := SpaceIdx?
        L1 := Name.Slice[0, Idx]
        L2 := Name.Slice[Idx + 1, Name.Length]
    then:
        (L1, L2)
    else:
        (Name, "")

FusePercentText(P : float)<transacts>:string =
    if (R := Round[P * 100.0]):
        if (R < 1, P > 0.0) then "1%" else "{R}%"
    else:
        "0%"

FuseDurationSeconds<public>(Outcomes : []fuse_rarity_outcome)<transacts>:float =
    var WSum : float = 0.0
    var PSum : float = 0.0
    for (O : Outcomes):
        set WSum += O.Probability * (RarityToLadderIndex(O.Rarity) * 1.0)
        set PSum += O.Probability
    Expected := if (PSum > 0.0) then WSum / PSum else 2.0
    EpicIdx := RarityToLadderIndex(character_rarity.Epic) * 1.0
    TopIdx := RarityToLadderIndex(character_rarity.Goat) * 1.0
    Q := if (TopIdx > EpicIdx) then (Expected - EpicIdx) / (TopIdx - EpicIdx) else 0.0
    QC := if (Q < 0.0) then 0.0 else if (Q > 1.0) then 1.0 else Q
    FUSE_MIN_DURATION_SECONDS + QC * (FUSE_MAX_DURATION_SECONDS - FUSE_MIN_DURATION_SECONDS)

FusePad2(N : int)<transacts>:string =
    if (N < 10) then "0{N}" else "{N}"

FuseFormatTime<public>(Seconds : float)<transacts>:string =
    if (Total := Floor[Seconds]):
        H := if (Q := Quotient[Total, 3600]) then Q else 0
        Rem := Total - H * 3600
        M := if (Q := Quotient[Rem, 60]) then Q else 0
        S := Rem - M * 60
        if (H > 0):
            "{H}h {FusePad2(M)}m"
        else if (M > 0):
            "{M}m {FusePad2(S)}s"
        else:
            "{S}s"
    else:
        "0s"

FuseCharBg(C : inventory_character)<transacts>:material =
    MI_Rarity_Frame{
        CharacterTexture := C.Texture
        color := ToColor(C.Rarity)
        IsSpecialCollection := if (C.Collection.Collection <> ecollection2.Default) then 1.0 else 0.0
        SpecialCollectionColor := ToColor(C.Collection.Collection)
    }

FuseOutcomeBg(Rep : each_character)<transacts>:material =
    MI_Rarity_Frame{
        CharacterTexture := Rep.Texture
        color := ToColor(Rep.Rarity)
        IsSpecialCollection := 0.0
    }

FuseEmptyBg()<transacts>:material =
    Materials.Colors.M_Translucent1{}

var ActiveFuseUIMap : weak_map(session, [agent]fuse_machine_ui) = map{}

OpenFuseUI<public>(Agent : agent):void=
    Session := GetSession()
    if (not ActiveFuseUIMap[Session]):
        if (set ActiveFuseUIMap[Session] = map{}) {}
    if (Old := ActiveFuseUIMap[Session][Agent]):
        Old.ForceCloseEvent.Signal()
    NewUI := fuse_machine_ui{Agent := Agent}
    if (set ActiveFuseUIMap[Session][Agent] = NewUI) {}
    spawn{NewUI.Open()}

fuse_machine_ui<public> := class:
    Agent<public> : agent
    var Widget : CapoUI.WBP_FuseMachine = CapoUI.WBP_FuseMachine{}
    var PlayerInventory : []inventory_character = array{}
    var Page : int = 0
    var Slots : []inventory_character = array{}
    var PageChars : [int]inventory_character = map{}
    StartedEvent : event() = event(){}
    ForceCloseEvent<public> : event() = event(){}

    Open<public>()<suspends>:void =
        if:
            Player := player[Agent]
            PlayerUI := GetPlayerUI[Player]
            AgentData := GetAgentData[Agent]
        then:
            RefreshInventoryData()
            RefreshAll()
            set Widget.SKIP_TEXT = CreateMessage("Skip Timer")
            PlayerUI.AddWidget(Widget, player_ui_slot{InputMode := ui_input_mode.All})

            race:
                InteractionLoop()
                LuckIconLoop()
                Widget.CLOSE_FUSE_WIDGET.Await()
                StartedEvent.Await()
                ForceCloseEvent.Await()
                AgentData.PlayerEvents.PlayerLeaveEvent.Await()

            PlayerUI.RemoveWidget(Widget)

    InteractionLoop()<suspends>:void =
        loop:
            race:
                Widget.ROT1_EVENT.Await(), OnRotClicked(0)
                Widget.ROT2_EVENT.Await(), OnRotClicked(1)
                Widget.ROT3_EVENT.Await(), OnRotClicked(2)
                Widget.ROT4_EVENT.Await(), OnRotClicked(3)
                Widget.ROT5_EVENT.Await(), OnRotClicked(4)
                Widget.ROT6_EVENT.Await(), OnRotClicked(5)
                Widget.DEL1_EVENT.Await(), OnDelClicked(0)
                Widget.DEL2_EVENT.Await(), OnDelClicked(1)
                Widget.DEL3_EVENT.Await(), OnDelClicked(2)
                Widget.DEL4_EVENT.Await(), OnDelClicked(3)
                Widget.DEL5_EVENT.Await(), OnDelClicked(4)
                Widget.LEFTARROW_EVENT.Await(), OnPageChange(-1)
                Widget.RIGHTARROW_EVENT.Await(), OnPageChange(1)
                Widget.CONFIRM_EVENT.Await(), OnConfirm()
                Widget.SKIP_EVENT.Await(), OnSkipClicked()
            Sleep(0.0)

    RefreshInventoryData():void =
        if (AgentData := GetAgentData[Agent]):
            set PlayerInventory = AgentData.GetAllCharacters()

    GetAvailable()<transacts>:[]inventory_character =
        for (C : PlayerInventory, not IsSlotted(C)?, RarityToLadderIndex(C.Rarity) >= FUSE_MIN_INPUT_LADDER_INDEX):
            C

    IsSlotted(C : inventory_character)<transacts>:logic =
        var Found : logic = false
        for (S : Slots):
            if (S.InstanceID = C.InstanceID):
                set Found = true
        Found

    RefreshAll():void =
        RefreshInventoryDisplay()
        RefreshSlotsDisplay()
        RefreshOutcomes()
        RefreshLuckIcon()

    RefreshLuckIcon():void =
        Mult := GetEventFuseLuckMult()
        if (Mult > 1.0):
            set Widget.LuckIcon = WBP.SpeedShop.LuckIcon
            set Widget.LuckVisible = true
        else:
            set Widget.LuckVisible = false

    LuckIconLoop()<suspends>:void =
        loop:
            RefreshLuckIcon()
            Sleep(1.0)

    RefreshInventoryDisplay():void =
        Available := GetAvailable()
        MaxPage := FuseMaxPage(Available.Length)
        if (Page > MaxPage) { set Page = MaxPage }
        if (Page < 0) { set Page = 0 }
        var NewPageChars : [int]inventory_character = map{}
        for (I := 0..FUSE_INV_PER_PAGE - 1):
            Idx := Page * FUSE_INV_PER_PAGE + I
            if (C := Available[Idx]):
                if (set NewPageChars[I] = C) {}
                SetRotDisplay(I, option{C})
            else:
                SetRotDisplay(I, false)
        set PageChars = NewPageChars

    RefreshSlotsDisplay():void =
        for (I := 0..FUSE_REQUIRED_INPUTS - 1):
            if (C := Slots[I]):
                SetYourBrainrotDisplay(I, option{C})
            else:
                SetYourBrainrotDisplay(I, false)

    RefreshOutcomes():void =
        RefreshTraitOutcome()
        if (Slots.Length > 0):
            Outcomes := FuseDisplayOutcomes(Slots)
            for (I := 0..3):
                if (O := Outcomes[I]) then SetOutcomeDisplay(I, option{O}) else SetOutcomeDisplay(I, false)

            Weights := ComputeCollectionWeights(Slots)
            var Total : float = 0.0
            for (W : Weights):
                set Total += W.Weight
            Sorted := FuseSortCollectionsDesc(Weights)
            for (I := 0..3):
                if (W := Sorted[I], Total > 0.0):
                    SetCollectionDisplay(I, ToString(W.Collection.Collection), FusePercentText(W.Weight / Total))
                else:
                    SetCollectionDisplay(I, "", "")

            if (Slots.Length >= FUSE_REQUIRED_INPUTS):
                set Widget.CONFIRM_TEXT = CreateMessage("FUSE")
            else:
                set Widget.CONFIRM_TEXT = CreateMessage("Add {FUSE_REQUIRED_INPUTS - Slots.Length} more")
        else:
            for (I := 0..3):
                SetOutcomeDisplay(I, false)
                SetCollectionDisplay(I, "", "")
            set Widget.CONFIRM_TEXT = CreateMessage("Add {FUSE_REQUIRED_INPUTS} brainrots")

    FuseSortCollectionsDesc(Weights : []fuse_collection_weight):[]fuse_collection_weight =
        var Remaining : []fuse_collection_weight = Weights
        var Sorted : []fuse_collection_weight = array{}
        loop:
            if (Remaining.Length <= 0):
                break
            var BestIdx : int = 0
            var BestW : float = -1.0
            for (I -> W : Remaining):
                if (BestW < 0.0 or W.Weight > BestW):
                    set BestW = W.Weight
                    set BestIdx = I
            if (Best := Remaining[BestIdx]):
                set Sorted += array{Best}
                if (NewRemaining := Remaining.RemoveElement[BestIdx]):
                    set Remaining = NewRemaining
                else:
                    break
            else:
                break
        Sorted

    OnRotClicked(Idx : int):void =
        if (C := PageChars[Idx], Slots.Length < FUSE_REQUIRED_INPUTS, not IsSlotted(C)?, RarityToLadderIndex(C.Rarity) >= FUSE_MIN_INPUT_LADDER_INDEX):
            set Slots += array{C}
            RefreshAll()

    OnDelClicked(Idx : int):void =
        if (Slots[Idx]):
            var NewSlots : []inventory_character = array{}
            for (I -> S : Slots, I <> Idx):
                set NewSlots += array{S}
            set Slots = NewSlots
            RefreshAll()

    OnPageChange(Dir : int):void =
        Available := GetAvailable()
        MaxPage := FuseMaxPage(Available.Length)
        New := Page + Dir
        if (New >= 0, New <= MaxPage):
            set Page = New
            RefreshAll()

    OnConfirm():void =
        if (AgentData := GetAgentData[Agent]):
            TryStartFuse(AgentData)

    TryStartFuse(AgentData : agent_data):void =
        if:
            Slots.Length >= FUSE_REQUIRED_INPUTS
            not AgentData.IsUpgradingCharacter?
            not AgentData.HasFuse[]
            not AgentData.IsInTrade?
            OwnedSlots := for (C : Slots, AgentData.OwnsCharacterInstance[C.InstanceID]) { C }
            OwnedSlots.Length = Slots.Length
            Outcomes := ComputeRarityOutcomes(Slots)
            Outcome := RollRarityOutcome(Outcomes)?
            Collection := RollCollection(ComputeCollectionWeights(Slots))?
        then:
            Duration := FuseDurationSeconds(Outcomes)
            var TotalLevel : int = 0
            for (S : Slots):
                set TotalLevel += S.Level
            NewLevel := if (Avg := Quotient[TotalLevel, Slots.Length]) then Max(1, Avg) else 1
            Consumed := Slots
            set Slots = array{}
            for (C : Consumed):
                AgentData.RemoveCharacterFromPlayer(C, Agent)
            RolledTraits := RollFuseTraits(Consumed)
            AgentData.StartFuse(Outcome.RepChar.Name, Collection, NewLevel, Duration, RolledTraits)
            if (SaveData[Agent]) {}
            SpawnNotification(Agent, notification_type.Info, "Fusing started — ready in {FuseFormatTime(Duration)}")
            GetEvent().AudioEvents.SuccessAudioEvent.Signal(Agent)
            StartedEvent.Signal()

    OnSkipClicked()<suspends>:void =
        if (Slots.Length < FUSE_REQUIRED_INPUTS):
            SpawnNotification(Agent, notification_type.Error, "Add {FUSE_REQUIRED_INPUTS} brainrots first")
        else:
            if:
                Player := player[Agent]
                AgentData := GetAgentData[Agent]
                not AgentData.IsUpgradingCharacter?
                not AgentData.HasFuse[]
                not AgentData.IsInTrade?
            then:
                Result := BuyOffer(Player, ExampleOffers.fuse_skip{})
                if (Result?):
                    ConsumeEntitlement(Player, Entitlements.fuse_skip, ?Count := 1)
                    if:
                        OwnedSlots := for (C : Slots, AgentData.OwnsCharacterInstance[C.InstanceID]) { C }
                        OwnedSlots.Length = Slots.Length
                        not AgentData.IsInTrade?
                        Outcomes := ComputeRarityOutcomes(Slots)
                        Outcome := RollRarityOutcome(Outcomes)?
                        Collection := RollCollection(ComputeCollectionWeights(Slots))?
                    then:
                        var TotalLevel : int = 0
                        for (S : Slots):
                            set TotalLevel += S.Level
                        NewLevel := if (Avg := Quotient[TotalLevel, Slots.Length]) then Max(1, Avg) else 1
                        Consumed := Slots
                        set Slots = array{}
                        for (C : Consumed):
                            AgentData.RemoveCharacterFromPlayer(C, Agent)
                        RolledTraits := RollFuseTraits(Consumed)
                        AgentData.StartFuse(Outcome.RepChar.Name, Collection, NewLevel, 0.0, RolledTraits)
                        if (SaveData[Agent]) {}
                        spawn{ AgentData.ClaimFuse(Agent) }
                        StartedEvent.Signal()

    SetRotBg(Idx : int, Bg : material):void =
        case (Idx):
            0 => set Widget.ROT1_RARITYBG = Bg
            1 => set Widget.ROT2_RARITYBG = Bg
            2 => set Widget.ROT3_RARITYBG = Bg
            3 => set Widget.ROT4_RARITYBG = Bg
            4 => set Widget.ROT5_RARITYBG = Bg
            5 => set Widget.ROT6_RARITYBG = Bg
            _=>

    SetYourBrainrotBg(Idx : int, Bg : material):void =
        case (Idx):
            0 => set Widget.YOURBRAINROT1_RARITYBG = Bg
            1 => set Widget.YOURBRAINROT2_RARITYBG = Bg
            2 => set Widget.YOURBRAINROT3_RARITYBG = Bg
            3 => set Widget.YOURBRAINROT4_RARITYBG = Bg
            4 => set Widget.YOURBRAINROT5_RARITYBG = Bg
            _=>

    SetOutcomeBg(Idx : int, Bg : material):void =
        case (Idx):
            0 => set Widget.OUTCOME1_RARITYBG = Bg
            1 => set Widget.OUTCOME2_RARITYBG = Bg
            2 => set Widget.OUTCOME3_RARITYBG = Bg
            3 => set Widget.OUTCOME4_RARITYBG = Bg
            _=>

    SetRotTrait(Idx : int, Trait : etrait):void =
        Icon := GetTraitIcon(Trait)
        On : logic = if (Trait <> etrait.None) then true else false
        case (Idx):
            0 =>
                set Widget.trait1inventory = Icon
                set Widget.trait1inventoryvisible = On
            1 =>
                set Widget.trait1inventory_0 = Icon
                set Widget.trait1inventoryvisible_0 = On
            2 =>
                set Widget.trait1inventory_1 = Icon
                set Widget.trait1inventoryvisible_1 = On
            3 =>
                set Widget.trait1inventory_2 = Icon
                set Widget.trait1inventoryvisible_2 = On
            4 =>
                set Widget.trait1inventory_3 = Icon
                set Widget.trait1inventoryvisible_3 = On
            5 =>
                set Widget.trait1inventory_4 = Icon
                set Widget.trait1inventoryvisible_4 = On
            _=>

    SetYourBrainrotTrait(Idx : int, Trait : etrait):void =
        Icon := GetTraitIcon(Trait)
        On : logic = if (Trait <> etrait.None) then true else false
        case (Idx):
            0 =>
                set Widget.trait1input = Icon
                set Widget.trait1inputvisible = On
            1 =>
                set Widget.trait1input_0 = Icon
                set Widget.trait1inputvisible_0 = On
            2 =>
                set Widget.trait1input_1 = Icon
                set Widget.trait1inputvisible_1 = On
            3 =>
                set Widget.trait1input_2 = Icon
                set Widget.trait1inputvisible_2 = On
            4 =>
                set Widget.trait1input_3 = Icon
                set Widget.trait1inputvisible_3 = On
            _=>

    SetOutcomeTrait(Idx : int, On : logic):void =
        Icon := WBP.SpeedShop.LightIconTrait
        case (Idx):
            0 =>
                set Widget.trait1outcome = Icon
                set Widget.trait1outcomevisible = On
            1 =>
                set Widget.trait1outcome_0 = Icon
                set Widget.trait1outcomevisible_0 = On
            2 =>
                set Widget.trait1outcome_1 = Icon
                set Widget.trait1outcomevisible_1 = On
            3 =>
                set Widget.trait1outcome_2 = Icon
                set Widget.trait1outcomevisible_2 = On
            _=>

    SetRotDisplay(Idx : int, MaybeChar : ?inventory_character):void =
        if (C := MaybeChar?):
            NL := FuseSplitName(C.Name)
            SetRotBg(Idx, FuseCharBg(C))
            SetRotTrait(Idx, C.PrimaryTrait())
            case (Idx):
                0 => SetRot1(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                1 => SetRot2(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                2 => SetRot3(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                3 => SetRot4(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                4 => SetRot5(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                5 => SetRot6(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                _=>
        else:
            SetRotBg(Idx, FuseEmptyBg())
            SetRotTrait(Idx, etrait.None)
            case (Idx):
                0 => SetRot1(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                1 => SetRot2(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                2 => SetRot3(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                3 => SetRot4(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                4 => SetRot5(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                5 => SetRot6(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                _=>

    SetRot1(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.ROT1_NAMELINE1 = N1; set Widget.ROT1_NAMELINE2 = N2; set Widget.ROT1_LVL = Lvl
        set Widget.ROT1_RARITY = Rar; set Widget.ROT1_RARITYCOLOUR = Col
    SetRot2(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.ROT2_NAMELINE1 = N1; set Widget.ROT2_NAMELINE2 = N2; set Widget.ROT2_LVL = Lvl
        set Widget.ROT2_RARITY = Rar; set Widget.ROT2_RARITYCOLOUR = Col
    SetRot3(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.ROT3_NAMELINE1 = N1; set Widget.ROT3_NAMELINE2 = N2; set Widget.ROT3_LVL = Lvl
        set Widget.ROT3_RARITY = Rar; set Widget.ROT3_RARITYCOLOUR = Col
    SetRot4(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.ROT4_NAMELINE1 = N1; set Widget.ROT4_NAMELINE2 = N2; set Widget.ROT4_LVL = Lvl
        set Widget.ROT4_RARITY = Rar; set Widget.ROT4_RARITYCOLOUR = Col
    SetRot5(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.ROT5_NAMELINE1 = N1; set Widget.ROT5_NAMELINE2 = N2; set Widget.ROT5_LVL = Lvl
        set Widget.ROT5_RARITY = Rar; set Widget.ROT5_RARITYCOLOUR = Col
    SetRot6(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.ROT6_NAMELINE1 = N1; set Widget.ROT6_NAMELINE2 = N2; set Widget.ROT6_LVL = Lvl
        set Widget.ROT6_RARITY = Rar; set Widget.ROT6_RARITYCOLOUR = Col

    SetYourBrainrotDisplay(Idx : int, MaybeChar : ?inventory_character):void =
        if (C := MaybeChar?):
            NL := FuseSplitName(C.Name)
            SetYourBrainrotBg(Idx, FuseCharBg(C))
            SetYourBrainrotTrait(Idx, C.PrimaryTrait())
            case (Idx):
                0 => SetYourBrainrot1(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                1 => SetYourBrainrot2(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                2 => SetYourBrainrot3(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                3 => SetYourBrainrot4(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                4 => SetYourBrainrot5(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage("Lvl {C.Level}"), CreateMessage(ToString(C.Rarity)), ToColor(C.Rarity))
                _=>
        else:
            SetYourBrainrotBg(Idx, FuseEmptyBg())
            SetYourBrainrotTrait(Idx, etrait.None)
            case (Idx):
                0 => SetYourBrainrot1(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                1 => SetYourBrainrot2(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                2 => SetYourBrainrot3(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                3 => SetYourBrainrot4(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                4 => SetYourBrainrot5(CreateMessage(""), CreateMessage(""), CreateMessage(""), CreateMessage(""), NamedColors.White)
                _=>

    SetYourBrainrot1(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.YOURBRAINROT1_NAMELINE1 = N1; set Widget.YOURBRAINROT1_NAMELINE2 = N2; set Widget.YOURBRAINROT1_LVL = Lvl
        set Widget.YOURBRAINROT1_RARITY = Rar; set Widget.YOURBRAINROT1_RARITYCOLOUR = Col
    SetYourBrainrot2(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.YOURBRAINROT2_NAMELINE1 = N1; set Widget.YOURBRAINROT2_NAMELINE2 = N2; set Widget.YOURBRAINROT2_LVL = Lvl
        set Widget.YOURBRAINROT2_RARITY = Rar; set Widget.YOURBRAINROT2_RARITYCOLOUR = Col
    SetYourBrainrot3(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.YOURBRAINROT3_NAMELINE1 = N1; set Widget.YOURBRAINROT3_NAMELINE2 = N2; set Widget.YOURBRAINROT3_LVL = Lvl
        set Widget.YOURBRAINROT3_RARITY = Rar; set Widget.YOURBRAINROT3_RARITYCOLOUR = Col
    SetYourBrainrot4(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.YOURBRAINROT4_NAMELINE1 = N1; set Widget.YOURBRAINROT4_NAMELINE2 = N2; set Widget.YOURBRAINROT4_LVL = Lvl
        set Widget.YOURBRAINROT4_RARITY = Rar; set Widget.YOURBRAINROT4_RARITYCOLOUR = Col
    SetYourBrainrot5(N1 : message, N2 : message, Lvl : message, Rar : message, Col : color):void =
        set Widget.YOURBRAINROT5_NAMELINE1 = N1; set Widget.YOURBRAINROT5_NAMELINE2 = N2; set Widget.YOURBRAINROT5_LVL = Lvl
        set Widget.YOURBRAINROT5_RARITY = Rar; set Widget.YOURBRAINROT5_RARITYCOLOUR = Col

    SetOutcomeDisplay(Idx : int, MaybeOutcome : ?fuse_rarity_outcome):void =
        if (O := MaybeOutcome?):
            NL := FuseSplitName(O.RepChar.Name)
            Pct := FusePercentText(O.Probability)
            SetOutcomeBg(Idx, FuseOutcomeBg(O.RepChar))
            SetOutcomeTrait(Idx, false)
            case (Idx):
                0 => SetOutcome1(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage(Pct))
                1 => SetOutcome2(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage(Pct))
                2 => SetOutcome3(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage(Pct))
                3 => SetOutcome4(CreateMessage(NL(0)), CreateMessage(NL(1)), CreateMessage(Pct))
                _=>
        else:
            SetOutcomeBg(Idx, FuseEmptyBg())
            SetOutcomeTrait(Idx, false)
            case (Idx):
                0 => SetOutcome1(CreateMessage(""), CreateMessage(""), CreateMessage(""))
                1 => SetOutcome2(CreateMessage(""), CreateMessage(""), CreateMessage(""))
                2 => SetOutcome3(CreateMessage(""), CreateMessage(""), CreateMessage(""))
                3 => SetOutcome4(CreateMessage(""), CreateMessage(""), CreateMessage(""))
                _=>

    SetOutcome1(N1 : message, N2 : message, Pct : message):void =
        set Widget.OUTCOME1_NAMELINE1 = N1; set Widget.OUTCOME1_NAMELINE2 = N2; set Widget.OUTCOME1_PERCENT = Pct
    SetOutcome2(N1 : message, N2 : message, Pct : message):void =
        set Widget.OUTCOME2_NAMELINE1 = N1; set Widget.OUTCOME2_NAMELINE2 = N2; set Widget.OUTCOME2_PERCENT = Pct
    SetOutcome3(N1 : message, N2 : message, Pct : message):void =
        set Widget.OUTCOME3_NAMELINE1 = N1; set Widget.OUTCOME3_NAMELINE2 = N2; set Widget.OUTCOME3_PERCENT = Pct
    SetOutcome4(N1 : message, N2 : message, Pct : message):void =
        set Widget.OUTCOME4_NAMELINE1 = N1; set Widget.OUTCOME4_NAMELINE2 = N2; set Widget.OUTCOME4_PERCENT = Pct

    SetCollectionDisplay(Idx : int, Name : string, Pct : string):void =
        NameMsg := CreateMessage(Name)
        PctMsg := CreateMessage(Pct)
        case (Idx):
            0 => set Widget.DEFAULT1_TEXT = NameMsg
            1 => set Widget.DEFAULT2_TEXT = NameMsg
            2 => set Widget.DEFAULT3_TEXT = NameMsg
            3 => set Widget.DEFAULT4_TEXT = NameMsg
            _=>
        case (Idx):
            0 => set Widget.PERCENT1_TEXT = PctMsg
            1 => set Widget.PERCENT2_TEXT = PctMsg
            2 => set Widget.PERCENT3_TEXT = PctMsg
            3 => set Widget.PERCENT4_TEXT = PctMsg
            _=>

    SetTraitDisplay(Name : string, Pct : string):void =
        set Widget.TRAIT1_TEXT = CreateMessage(Name)
        set Widget.TRAIT1_PERCENT = CreateMessage(Pct)

    RefreshTraitOutcome():void =
        var BestName : string = ""
        var BestCount : int = 0
        for (Tr : GetAllTraits()):
            var Count : int = 0
            for (C : Slots, TraitListHas(C.Traits, Tr.Id)?):
                set Count += 1
            if (Count > BestCount):
                set BestCount = Count
                set BestName = Tr.Name
        if (BestCount > 0):
            SetTraitDisplay(BestName, FusePercentText((BestCount * 1.0) / (FUSE_REQUIRED_INPUTS * 1.0)))
        else:
            SetTraitDisplay("", "")
