using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }
using { /UnrealEngine.com/Temporary/UI }
using { /Fortnite.com/UI }
using { /UnrealEngine.com/Temporary/SpatialMath }
using { /Fortnite.com/Game }
using { /Verse.org/Assets }
using { /Fortnite.com/Characters }
using { /Verse.org/Colors }
using { /Verse.org/Colors/NamedColors }
S2MOneShot<localizes>(value:string)<computes> : message = "{value}"

PowerTextures :[]texture = array:
    GunGameImages.SpeedIcon
     GunGameImages.RedeployIcon
     GunGameImages.InstantIcon
     GunGameImages.FlightIcon
     GunGameImages.NukeIcon
     GunGameImages.KillStreakComplete

Super_Powers := class<concrete>:
    @editable DefaultClass : class_and_team_selector_device = class_and_team_selector_device{}
    @editable MovementModulator : movement_modulator_device = movement_modulator_device{}
    @editable RedeployClass : class_and_team_selector_device = class_and_team_selector_device{}
    @editable InstantReloadClass : class_and_team_selector_device = class_and_team_selector_device{}
    @editable FlightClass : class_and_team_selector_device = class_and_team_selector_device{}
    @editable Explosives : []explosive_device = array{}
    @editable SuperPowerHudMessages : SuperPower_HudMessage = SuperPower_HudMessage{}

SuperPower_HudMessage := class<concrete>:
    @editable SpeedHudMessage : hud_message_device= hud_message_device{}
    @editable RedeployHudMessage : hud_message_device= hud_message_device{}
    @editable InstantReloadHudMessage : hud_message_device= hud_message_device{}
    @editable FlightHudMessage : hud_message_device= hud_message_device{}
    @editable NukeHudMessage : hud_message_device= hud_message_device{}

Nuke_Stuff := class<concrete>:
    @editable NukeSound:  audio_player_device = audio_player_device{}
    @editable Cinematic : cinematic_sequence_device = cinematic_sequence_device{}

General_Stuff  :=  class<concrete>:
    @editable WeaponGoal : int = 1
    @editable Weapons : item_granter_device = item_granter_device{}
    @editable Spawners : []player_spawner_device = array{}
    @editable KillStreakGoals : ?KillStreak_Goals = false
    @editable PrestigeRankUpHudMessage : hud_message_device = hud_message_device{}

KillStreak_Goals := class<concrete>:
    @editable value1 : int = 0
    @editable value2 : int = 0
    @editable value3 : int = 0
    @editable value4 : int = 0
    @editable value5 : int = 0

Debug_Stuff := class<concrete>:
    @editable IncrementKills : button_device = button_device{ }

OneShotCode := class(creative_device):
    var PlayerStatsManager : player_stats_manager = player_stats_manager{}

    @editable General  : General_Stuff = General_Stuff{}
    @editable SuperPowers : Super_Powers = Super_Powers{}
    @editable Nuke : Nuke_Stuff = Nuke_Stuff{}
    @editable Debug : Debug_Stuff = Debug_Stuff{}

    var Custom_Player_Map: [player]Custom_Player_2 = map{}

    var WeaponGoal : int = 0

    var KillStreakValues:  []int = array{3,5,8,10,30}

    MakeArray():void=
       if(KillStreakGoals := General.KillStreakGoals?):
        set KillStreakValues = array{KillStreakGoals.value1,KillStreakGoals.value2,KillStreakGoals.value3,KillStreakGoals.value4,KillStreakGoals.value5}

    var KillStreakNames : []string = array{"Speed","Redeploy","Reload","Flight","Nuke","KillStreak"}

    OnBegin<override>()<suspends>:void=

        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)

        Debug.IncrementKills.InteractedWithEvent.Subscribe(AddElimButton)

        InitValues()

        InitSpawners()

        InitPlayers()

    InitValues():void=
       set WeaponGoal = General.WeaponGoal
       MakeArray()

    InitSpawners():void=
        for(Spawner:General.Spawners):
            Spawner.SpawnedEvent.Subscribe(OnPlayerJoined)
            Spawner.SpawnedEvent.Subscribe(GrantWeapon)

    GrantWeapon(Player:agent):void=
            if(CustomPlayer1 := Custom_Player_Map[player[Player]]):
                WeaponIdx := CustomPlayer1.Weapon
                General.Weapons.CycleToRandomItem(Player)

    OnPlayerJoined(PlayerJoining:agent):void=

        if(Player := player[PlayerJoining]):
            # SpawnedEvent also fires on respawn. Keep the existing player state in that case.
            if(PlayerExists := Custom_Player_Map[Player]):
            else:
                PlayerStatsManager.InitializePlayer(Player)
              if(CurrentPlayerStats := PlayerStatsManager.GetPlayerStats[Player]):
                 if. CurrentPlayerStats.Weapon.CurrentValue = 0 then. PlayerStatsManager.RecordPlayerStat(PlayerJoining, DataType.Weapon, ?Value := 1)
              if(CurrentPlayerStats := PlayerStatsManager.GetPlayerStats[Player]):

                if. FC := Player.GetFortCharacter[] then. FC.EliminatedEvent().Subscribe(OnEliminated)

                CustomPlayer1:= Custom_Player_2{Player := Player, WeaponGoal := WeaponGoal}
                option. set  Custom_Player_Map[Player] = CustomPlayer1
                set CustomPlayer1.Prestige = CurrentPlayerStats.Prestige.CurrentValue
                set CustomPlayer1.Weapon = CurrentPlayerStats.Weapon.CurrentValue
                UpdateKillStreak(CustomPlayer1,PlayerJoining)

                CustomPlayer1.AddUiToPlayer()
                Print("Player Joined / Added")

    OnEliminated(ER:elimination_result):void=
        Eliminated := option. ER.EliminatedCharacter.GetAgent[]
        Eliminating := option. ER.EliminatingCharacter?.GetAgent[]
        if(EliminatedPlayer := player[Eliminated?], EliminatorPlayer := player[Eliminating?],CustomPlayer1Eliminated := Custom_Player_Map[EliminatedPlayer],CustomPlayer1Eliminator := Custom_Player_Map[EliminatorPlayer]):
           if(EliminatedPlayer = EliminatorPlayer):
                Print("Player Eliminated Himself")
                CustomPlayer1Eliminated.Reset()
                CheckSuperPowers(CustomPlayer1Eliminated.KillStreak,EliminatedPlayer)
                UpdateKillStreak(CustomPlayer1Eliminated,EliminatedPlayer)
                Print("Player Eliminated")

           else:
                CustomPlayer1Eliminated.Reset()
                CheckSuperPowers(CustomPlayer1Eliminated.KillStreak,EliminatedPlayer)
                UpdateKillStreak(CustomPlayer1Eliminated,EliminatedPlayer)
                Print("Player Eliminated")

            if:
                CurrentPlayerStats := PlayerStatsManager.GetPlayerStats[EliminatorPlayer]
                CurrentWeapon := CurrentPlayerStats.Weapon.CurrentValue
                CurrentPrestige := CurrentPlayerStats.Prestige.CurrentValue
            then:
                PlayerStatsManager.RecordPlayerStat(EliminatorPlayer, DataType.Weapon, ?Value := CurrentWeapon + 1)
                RankUp :=  CustomPlayer1Eliminator.UpdateUI(CurrentWeapon + 1)
                if. RankUp? then (General.PrestigeRankUpHudMessage.Show(EliminatorPlayer),PlayerStatsManager.RecordPlayerStat(EliminatorPlayer, DataType.Weapon, ?Value := 1),PlayerStatsManager.RecordPlayerStat(EliminatorPlayer, DataType.Prestige, ?Value := CurrentPrestige + 1))
                WeaponIdx := CustomPlayer1Eliminator.Weapon
                General.Weapons.CycleToRandomItem(EliminatorPlayer)
                CheckSuperPowers(CustomPlayer1Eliminator.KillStreak,EliminatorPlayer)
                UpdateKillStreak(CustomPlayer1Eliminator,EliminatorPlayer)

    AddElimButton(Eliminator:agent):void=
        if:
            CustomPlayer1 := Custom_Player_Map[Eliminator]
            CurrentPlayerStats := PlayerStatsManager.GetPlayerStats[Eliminator]
            CurrentWeapon := CurrentPlayerStats.Weapon.CurrentValue
            CurrentPrestige := CurrentPlayerStats.Prestige.CurrentValue
        then:
             PlayerStatsManager.RecordPlayerStat(Eliminator, DataType.Weapon, ?Value := CurrentWeapon + 1)
             RankUp :=  CustomPlayer1.UpdateUI(CurrentWeapon + 1)
             if. RankUp? then (General.PrestigeRankUpHudMessage.Show(Eliminator),PlayerStatsManager.RecordPlayerStat(Eliminator, DataType.Weapon, ?Value := 1),PlayerStatsManager.RecordPlayerStat(Eliminator, DataType.Prestige, ?Value := CurrentPrestige + 1))
             WeaponIdx := CustomPlayer1.Weapon
             General.Weapons.CycleToRandomItem(Eliminator)
             CheckSuperPowers(CustomPlayer1.KillStreak,Eliminator)
             UpdateKillStreak(CustomPlayer1,Eliminator)

    Explode(Agent:agent)<suspends>:void=
        Nuke.Cinematic.Play(Agent)
        Sleep(12.0)
        Players1 := GetPlayspace().GetPlayers()
        for(Player:Players1,Explosive:SuperPowers.Explosives):
            if:
                 FortCharacter := Player.GetFortCharacter[]
                 CharacterTranslation := FortCharacter.GetTransform()
            then:
             if (Explosive.TeleportTo[CharacterTranslation]):
                  Sleep(0.0)
                  Explosive.Explode(Agent)
        Sleep(0.1)
        for(CustomPlayer1 : Custom_Player_Map):
            CustomPlayer1.AddBlackScreen()
        Sleep(8.0)
        Players := GetPlayspace().GetPlayers()
        for(Player: Players):
            if(CustomPlayer1 := Custom_Player_Map[Player]):
                CustomPlayer1.RemoveBlackScreen()
        for(Explosive : SuperPowers.Explosives):
            Explosive.Reset()

    UpdateKillStreak(CustomPlayer1:Custom_Player_2,Eliminator:agent):void=
        KillStreakRank  :=  binarySearch(KillStreakValues,CustomPlayer1.KillStreak,0,KillStreakValues.Length-1)
        if. Texture := PowerTextures[KillStreakRank]  then. CustomPlayer1.PowerTextureBlock.SetImage(Texture)
        if(CurrentGoal := KillStreakValues[KillStreakRank],CurrentName := KillStreakNames[KillStreakRank]):
          CustomPlayer1.KillstreakTextBlock.SetText(S2MOneShot("{CurrentName}: {CustomPlayer1.KillStreak}/{CurrentGoal}"))
        else if(CurrentName := KillStreakNames[KillStreakNames.Length-1],CurrentGoal := KillStreakValues[KillStreakValues.Length-1]):
          CustomPlayer1.KillstreakTextBlock.SetText(S2MOneShot("{CurrentName}: {CustomPlayer1.KillStreak}"))

    CheckSuperPowers(KillStreak : int ,Player:agent):void=
          if(KillStreak = KillStreakValues[0]):
            SuperPowers.MovementModulator.Activate(Player)
            SuperPowers.SuperPowerHudMessages.SpeedHudMessage.Show(Player)
            Print("Speed")
          else if(KillStreak = KillStreakValues[1]):
            SuperPowers.RedeployClass.ChangeClass(Player)
            SuperPowers.SuperPowerHudMessages.RedeployHudMessage.Show(Player)
            Print("Redeploy")
          else if(KillStreak = KillStreakValues[2]):
            SuperPowers.InstantReloadClass.ChangeClass(Player)
            SuperPowers.SuperPowerHudMessages.InstantReloadHudMessage.Show(Player)
            Print("Reload")
          else if(KillStreak = KillStreakValues[3]):
            SuperPowers.FlightClass.ChangeClass(Player)
            SuperPowers.SuperPowerHudMessages.FlightHudMessage.Show(Player)
            Print("Flight")
          else if(KillStreak = KillStreakValues[4]):
            for(Agent : GetPlayspace().GetPlayers()):
                Nuke.NukeSound.Play(Agent)
            spawn. Explode(Player)
            SuperPowers.SuperPowerHudMessages.NukeHudMessage.SetText(AgentToString(Player))
            SuperPowers.SuperPowerHudMessages.NukeHudMessage.Show()
            Print("NUKE")
          else if(KillStreak = 0):
            Print("Default Class")
            SuperPowers.DefaultClass.ChangeClass(Player)

    AgentToString<localizes>(Agent:agent)<computes> : message = "{Agent} HAS ACTIVATED NUKE"

    OnPlayerLeft(PlayerLeaving : agent):void=
        var NewMap : [player]Custom_Player_2 = map{}
        if(Player := player[PlayerLeaving]):
            for(Key -> Value : Custom_Player_Map, Key <> Player):
                set NewMap = ConcatenateMaps(NewMap, map{Key => Value})
            set Custom_Player_Map = NewMap
            Print("Player Removed")

    InitPlayers():void=
        Players := GetPlayspace().GetPlayers()
        PlayerStatsManager.InitializeAllPlayers(Players)
        for(Player: Players):
            OnPlayerJoined(Player)
            GrantWeapon(Player)

    binarySearch(arr: []int, target: int, left: int, right: int):int=
        if (left > right) {
            return left
        }
        var Mid:int=0
        if(mid : int = Floor((left + right) / 2)):
            set Mid = mid
        if (target < arr[Mid]):
            return binarySearch(arr, target, left, Mid - 1)
        else:
            return binarySearch(arr, target, Mid + 1, right)

Custom_Player_2 := class<unique>:
  Player : agent
  WeaponGoal : int

  var Prestige : int = 0
  var Weapon :  int = 1
  var KillStreak : int = 0

  var BlackScreen : overlay = overlay{}
  var PrestigeTextBlock : text_block = text_block{DefaultTextColor:=color{R:= 1.0,G:= 1.0,B:= 1.0},DefaultShadowOpacity:= 1.0,DefaultShadowColor:=Black,DefaultShadowOffset:=option{vector2{X:=2.5,Y:=2.5}}}
  var WeaponTextBlock : text_block = text_block{DefaultTextColor:=color{R:= 1.0,G:= 1.0,B:= 1.0},DefaultShadowOpacity:= 1.0,DefaultShadowColor:=Black,DefaultShadowOffset:=option{vector2{X:=2.5,Y:=2.5}}}
  var KillstreakTextBlock : text_block = text_block{DefaultTextColor:=color{R:= 1.0,G:= 1.0,B:= 1.0},DefaultShadowOpacity:= 1.0,DefaultShadowColor:=Black,DefaultShadowOffset:=option{vector2{X:=2.5,Y:=2.5}}}
  var PowerTextureBlock : texture_block = texture_block{DefaultImage := GunGameImages.SpeedIcon, DefaultDesiredSize := vector2{X:= 45.0,Y:= 45.0}}
  PrestigeTextureBlock : texture_block = texture_block{DefaultImage := GunGameImages.StarIcon, DefaultDesiredSize := vector2{X:= 45.0,Y:= 45.0}}
  WeapontextureBlock  : texture_block = texture_block{DefaultImage := GunGameImages.ShotgunIcon, DefaultDesiredSize := vector2{X:= 45.0,Y:= 45.0}}

  Reset():void=
    set KillStreak = 0

  UpdateUI(Value:int):logic=
    set Weapon = Value
    set KillStreak += 1
    if(Weapon > WeaponGoal):
        PrestigeRankUp()
        WeaponTextBlock.SetText(S2MOneShot("Weapon: {Weapon}/{WeaponGoal}"))
        return true
    else:
        WeaponTextBlock.SetText(S2MOneShot("Weapon: {Weapon}/{WeaponGoal}"))
        return false

  PrestigeRankUp():void=
    set Prestige += 1
    set Weapon = 1
    PrestigeTextBlock.SetText(S2MOneShot("Prestige: {Prestige}"))
    Print("Prestige Rank Up")

  AddUiToPlayer():void=
    if(PlayerUI := GetPlayerUI[player[Player]]):
        Canvas := CreateCanvas()
        PlayerUI.AddWidget(Canvas)

  AddBlackScreen():void=
      Canvas := BlackScreenCanvas()
        if(PlayerUI := GetPlayerUI[player[Player]]):
            PlayerUI.AddWidget(Canvas)

  RemoveBlackScreen():void=
      if(PlayerUI := GetPlayerUI[player[Player]]):
         PlayerUI.RemoveWidget(BlackScreen)

  CreateOverlay(TextureBlock:texture_block,TextBlock:text_block,Box : texture):overlay=
    Stack_box := stack_box:
        Orientation := orientation.Horizontal
          Slots:=array:
            stack_box_slot:
                Widget :=  TextureBlock
                HorizontalAlignment := horizontal_alignment.Left
                VerticalAlignment := vertical_alignment.Center
            stack_box_slot:
                Widget := TextBlock
                HorizontalAlignment := horizontal_alignment.Left
                VerticalAlignment := vertical_alignment.Top
                Padding := margin{Left := 10.0, Top := 2.0, Right := 0.0, Bottom := 0.0}

    var Overlay : overlay = overlay:
        Slots:=array:
            overlay_slot:
                Widget := texture_block{DefaultImage := Box,DefaultDesiredSize := vector2{X:= 320.0,Y:= 0.0}}
                HorizontalAlignment := horizontal_alignment.Left
                VerticalAlignment := vertical_alignment.Fill
            overlay_slot:
                Widget := Stack_box
                HorizontalAlignment := horizontal_alignment.Left
                VerticalAlignment := vertical_alignment.Fill

    return Overlay

  CreateCanvas():canvas=
    PrestigeTextBlock.SetText(S2MOneShot("Prestige: {Prestige}"))
    WeaponTextBlock.SetText(S2MOneShot("Weapon: {Weapon}/{WeaponGoal}"))
    KillstreakTextBlock.SetText(S2MOneShot("Speed: {KillStreak}/3"))
    StackBox := stack_box:
        Orientation := orientation.Vertical
        Slots:=array:
           stack_box_slot:
               Widget := CreateOverlay(PrestigeTextureBlock,PrestigeTextBlock,GunGameImages.PrestigeBox)
           stack_box_slot:
               Widget := CreateOverlay(WeapontextureBlock,WeaponTextBlock,GunGameImages.WeaponBox)
               Padding := margin{Left := 0.0, Top := 10.0, Right := 0.0, Bottom := 10.0}
           stack_box_slot:
                Widget := CreateOverlay(PowerTextureBlock,KillstreakTextBlock,GunGameImages.StreakBox)
    var Canvas : canvas = canvas:
        Slots:=array:
            canvas_slot:
                Widget := StackBox
                Anchors := anchors{Minimum := vector2{X := 1.0, Y := 1.0}, Maximum := vector2{X:= 1.0, Y := 1.0}}
                Offsets:= margin{Left := -321.0, Top := -541.0, Right := 0.0, Bottom := 0.0}
                SizeToContent := true
    return Canvas

  BlackScreenCanvas():overlay=
    var Overlay : overlay = overlay:
        Slots:=array:
            overlay_slot:
                Widget := color_block{DefaultColor := color{R:= 0.0,G:= 0.0,B:= 0.0},DefaultOpacity := 1.0}
                HorizontalAlignment := horizontal_alignment.Fill
                VerticalAlignment := vertical_alignment.Fill
    set BlackScreen = Overlay
