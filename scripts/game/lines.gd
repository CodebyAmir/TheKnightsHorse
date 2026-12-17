# Every word spoken in the game lives here, so the writing can be tuned in one place.
# K = Sir Osric (out loud, always). H = Pudding (thoughts only; horses are discreet).
#
# A Line is a Dictionary: {"who": "knight" | "horse" | "npc" | "bandit", "text": String}
# plus an optional "name" (read it with line.get("name")) for npcs and bandits.
# Use as:  const LinesM = preload("res://scripts/game/lines.gd")
extends RefCounted

const NAMES := {"knight": "Sir Osric", "horse": "Pudding"}

const LINES := {
	"intro": [
		{"who": "knight", "text": "Onward, Stormbreaker! Glory waits for no man!"},
		{"who": "horse", "text": "My name is Pudding. It is painted on the stable. He has read it."},
		{"who": "knight", "text": "To Lower Puddle! They have a dragon. Or a drain. The letter was smudged."},
		{"who": "horse", "text": "My job: get him there in one piece. His job: tell everyone he did it."},
	],

	"gate_seen": [{"who": "knight", "text": "A gate! Sealed by sorcery, no doubt."}, {"who": "horse", "text": "It is a latch."}],
	"gate_kicked": [{"who": "knight", "text": "It yields before my gaze!"}],
	"fence_jumped": [{"who": "knight", "text": "HA! I leapt it!"}, {"who": "horse", "text": "You sat. I leapt."}],

	"chickens_urge": [
		{"who": "knight", "text": "COCKATRICES! A whole brood! Their gaze turns men to stone!"},
		{"who": "horse", "text": "Chickens. Harmless. Let him have this one."},
	],
	"chickens_win": [{"who": "knight", "text": "They flee! Tell the bards: Sir Osric, Bane of the Serpent-Fowl!"}],
	"chickens_farmer": [{"who": "npc", "text": "Oi! You tin-plated oaf! Them are my best layers!", "name": "Farmer Hobb"}, {"who": "knight", "text": "You are welcome, madam!"}],
	"chickens_skip": [{"who": "knight", "text": "...We shall let them live. As a warning to others."}],
	"hen_in": [
		[{"who": "knight", "text": "One fiend imprisoned! Alive! Note the technique."}, {"who": "horse", "text": "It lives there."}],
		[{"who": "knight", "text": "Into the dungeon with you, serpent-fowl!"}],
		[{"who": "knight", "text": "It went quietly. They can smell authority."}, {"who": "horse", "text": "They can smell the corn in the pen."}],
		[{"who": "knight", "text": "Do not meet its gaze, Stormbreaker. I shall not either. I shall close my eyes."}],
		[{"who": "horse", "text": "Slowly. A hen has one idea at a time, and it must be mine."}],
	],
	"chickens_penned": [
		{"who": "knight", "text": "Every cockatrice taken ALIVE! The bards will need a longer song."},
		{"who": "npc", "text": "All six, and not a feather lost. Here, for his head. It kept the rain off my stew.", "name": "Farmer Hobb"},
		{"who": "knight", "text": "A shield! Blessed by a wise woman!"},
		{"who": "horse", "text": "It is a pot lid. It says SOUP on it. It will take one knock for him."},
	],
	"chickens_some": [
		{"who": "knight", "text": "Most of the brood, in irons. The rest may go and tell the others."},
		{"who": "horse", "text": "The rest are under the cart, telling nobody."},
	],

	"windmill_urge": [
		{"who": "knight", "text": "A GIANT! Four arms and no manners! CHARGE!"},
		{"who": "horse", "text": "It is a windmill. It grinds flour. It will also grind him."},
	],
	"windmill_heart": [
		{"who": "knight", "text": "I see its heart! Hanging by the door, bold as brass! One blow, Stormbreaker!"},
		{"who": "horse", "text": "That is the bell for flour. And the sails come round like a clock. I can count."},
	],
	"windmill_hint": [{"who": "horse", "text": "Go just after a sail has passed. Or there is a scarecrow in the wheat. He will not know the difference. Probably."}],
	"bell_win": [
		{"who": "knight", "text": "THROUGH THE HEART! Did you hear it cry out?"},
		{"who": "horse", "text": "It went ding. The miller will be out in a minute with a sack."},
	],
	"bell_again": [
		{"who": "knight", "text": "It still twitches. Good."},
		{"who": "knight", "text": "Ding. Yes. Remember that sound, giant."},
	],
	"scarecrow_win": [
		{"who": "knight", "text": "HAVE AT THEE! ...It has gone all strawy. A lesser giant, clearly. They all count!"},
		{"who": "horse", "text": "One scarecrow. Unarmed."},
	],
	"windmill_hit": [{"who": "knight", "text": "It struck me from behind! While I was in front of it!"}, {"who": "horse", "text": "I did try."}],
	"windmill_skip": [{"who": "knight", "text": "The giant will not come down and fight. COWARD!"}],

	"river_urge": [
		{"who": "knight", "text": "A bridge? Bridges are for merchants and geese. We FORD, like heroes!"},
		{"who": "horse", "text": "He is wearing forty pounds of steel. He does not float. We have tested this."},
	],
	"bridge_gap": [{"who": "horse", "text": "There is a hole in the bridge. Fine. I can jump a hole."}],
	"bridge_win": [{"who": "knight", "text": "We FLEW! I have always said I could fly."}, {"who": "horse", "text": "Technically I flew. You were luggage."}],
	"ford_win": [{"who": "knight", "text": "A masterful fording. Exactly as I planned."}, {"who": "horse", "text": "You were pointing the other way."}],
	"swim_start": [{"who": "horse", "text": "Out of my depth, with an anvil on my back. Swim. Do not stop."}],
	"sink_1": [{"who": "knight", "text": "I am not sinking. I am descending. Heroically."}],
	"sink_2": [{"who": "knight", "text": "Pudding. PUDDING. It is coming in at the visor."}],
	"swim_win": [
		{"who": "knight", "text": "We SWAM it! In full plate! Name another knight who floats!"},
		{"who": "horse", "text": "I floated. You were cargo, and you leaked."},
	],
	"river_dunk": [{"who": "knight", "text": "Blub... I meant to... blub..."}],
	"river_after": [{"who": "knight", "text": "The river attacked first."}, {"who": "horse", "text": "He sank like an anvil with opinions."}],
	"shallows": [{"who": "knight", "text": "My boots! These are my GOOD boots!"}],

	"bandits_meet": [
		{"who": "bandit", "text": "Well, well. A tin man on a pony.", "name": "Weasel"},
		{"who": "bandit", "text": "Toll is all your coin. And the pony.", "name": "Big Mabel"},
		{"who": "horse", "text": "Pony."},
		{"who": "knight", "text": "BRIGANDS! Stand aside, Stormbreaker. This is man’s work!"},
		{"who": "horse", "text": "I am literally underneath you."},
	],
	"bandits_hint": [{"who": "horse", "text": "They take it in turns. Hop clear when a club goes up, then kick whoever is bent over it."}],
	"dodge_first": [{"who": "knight", "text": "HA! I swayed aside like a reed!"}, {"who": "horse", "text": "I hopped. You went where the saddle went."}],
	"bandit_staggered": [{"who": "knight", "text": "He reels! Again, before he remembers which way up he goes!"}],
	"bandit_bowled": [
		[{"who": "knight", "text": "Ridden down! As the manual advises!"}, {"who": "horse", "text": "He will get up. They do, the first time."}],
		[{"who": "bandit", "text": "Oof! Who gallops INDOORS?", "name": "Weasel"}, {"who": "horse", "text": "We are in a forest."}],
	],
	"bandit_perfect": [
		[{"who": "knight", "text": "He lunged, I parried, he fell. In that order. Probably."}, {"who": "horse", "text": "He missed. I did not."}],
		[{"who": "knight", "text": "One stroke! I did not even look!"}, {"who": "horse", "text": "I know. I was there."}],
		[{"who": "knight", "text": "Felled in the very act of striking! That is in chapter four of the manual!"}],
	],
	"mabel_block": [
		{"who": "bandit", "text": "I have been kicked by cart horses, pony. From the front I see it coming.", "name": "Big Mabel"},
		{"who": "horse", "text": "Pony again. Right. Let her swing first. Or shout."},
	],
	"bandits_clean": [
		{"who": "knight", "text": "Three villains and not a mark on me. I am untouchable!"},
		{"who": "horse", "text": "You were out of reach. I arranged that."},
	],
	"bandit_kicked": [
		[{"who": "knight", "text": "Felled! By my blade!"}, {"who": "horse", "text": "That was my hoof."}],
		[{"who": "knight", "text": "Did you see that thrust? Textbook!"}],
		[{"who": "knight", "text": "Another villain tastes steel!"}, {"who": "horse", "text": "Tastes horseshoe. But go on."}],
	],
	"mabel_staggered": [{"who": "bandit", "text": "That horse KICKED me!", "name": "Big Mabel"}, {"who": "knight", "text": "A coward’s excuse!"}],
	"bandits_win": [{"who": "knight", "text": "Three villains, one sword. I barely felt it."}, {"who": "horse", "text": "You did not feel it at all."}],
	"bandit_struck": [{"who": "knight", "text": "A lucky blow! I was adjusting my visor!"}],
	"bandits_stunned": [{"who": "bandit", "text": "Gah! It SCREAMED at me!", "name": "Weasel"}],
	"barricade": [{"who": "knight", "text": "Their wall crumbles at my approach!"}],
	"barricade_crack": [
		{"who": "knight", "text": "It weakens! I can feel it weakening!"},
		{"who": "knight", "text": "Again! I am glaring at it as hard as I can!"},
		{"who": "horse", "text": "Somebody tied this properly. Annoying."},
	],
	"barricade_jump": [
		{"who": "knight", "text": "CLEARED IT! The whole fortress, in one bound! I barely bent my knees!"},
		{"who": "horse", "text": "You did not bend anything. You shut your eyes."},
	],
	"barricade_ram": [
		{"who": "knight", "text": "The fortress struck back! With STICKS!"},
		{"who": "horse", "text": "Pointed ones. Over it or through it. Not into it."},
	],
	"lid_lost": [{"who": "knight", "text": "My enchanted shield! It rang like a... like a pot lid."}, {"who": "horse", "text": "That was the soup’s last service."}],
	"bandits_sneak": [{"who": "knight", "text": "We... went around? Around is not in the stories."}],

	"finale": [
		{"who": "npc", "text": "It is him! The knight from the letter!", "name": "Villager"},
		{"who": "knight", "text": "People of Lower Puddle! Your troubles are over! I have slain giants, cockatrices, and a river!"},
		{"who": "npc", "text": "We only asked for someone to fix the well.", "name": "Villager"},
		{"who": "knight", "text": "...Then I shall slay the well."},
		{"who": "horse", "text": "Somebody give me an apple."},
	],

	# --- small talk, when nothing is happening
	"idle": [
		[{"who": "knight", "text": "Did I ever tell you how I won my spurs? I bought them."}],
		[{"who": "knight", "text": "A knight’s greatest weapon is his mind. Mine is very sharp. I keep it in the helmet."}],
		[{"who": "knight", "text": "You are a fine steed, Stormbreaker. Slow. But fine."}, {"who": "horse", "text": "I can gallop. I choose peace."}],
		[{"who": "knight", "text": "I cannot see a thing in this helm. That is how you know it is a good one."}],
		[{"who": "knight", "text": "When we arrive, let me do the talking. And the bowing. You just... stand."}],
		[{"who": "knight", "text": "Mother said I would never amount to anything. Well, look at me now, Mother. On a horse."}],
		[{"who": "knight", "text": "I smell adventure!"}, {"who": "horse", "text": "That is me. I rolled in something."}],
		[{"who": "knight", "text": "Hmm. Was the map this way up?"}],
		[{"who": "knight", "text": "One day they will write songs about us. Mostly me."}],
		[{"who": "knight", "text": "My armour chafes. Heroes chafe. It is in all the stories, between the lines."}],
		[{"who": "knight", "text": "I named my sword. It is called Sword. I was busy that day."}],
		[{"who": "knight", "text": "If we meet a dragon, I shall take the front half."}, {"who": "horse", "text": "Generous."}],
		[{"who": "knight", "text": "Left, right, left... no. That is marching. What do horses do?"}, {"who": "horse", "text": "Whatever is needed, apparently."}],
		[{"who": "knight", "text": "Lovely day for it. Whatever it turns out to be."}],
	],

	# --- reactions
	"jump": [{"who": "knight", "text": "Hup!"}, {"who": "knight", "text": "Hoo!"}, {"who": "knight", "text": "Wheee... I mean, FORWARD!"}],
	"gallop": [{"who": "knight", "text": "Faster! The wind itself fears us!"}, {"who": "knight", "text": "Yes! YES! This is what the songs are about!"}],
	"tired": [{"who": "horse", "text": "I need a minute. And an apple."}, {"who": "horse", "text": "My legs are filing a complaint."}],
	"eat_k": [{"who": "knight", "text": "Must you? We are on a QUEST."}, {"who": "knight", "text": "Again with the eating."}, {"who": "knight", "text": "A hero does not stop for snacks. A hero brings snacks."}],
	"eat_h": [{"who": "horse", "text": "Apple. Finally, some good news."}, {"who": "horse", "text": "Crunchy. No notes."}, {"who": "horse", "text": "Worth the detour."}],
	"hay_h": [{"who": "horse", "text": "Hay. The breakfast of champions and also of me."}],
	"drink_h": [{"who": "horse", "text": "Trough water. A fine vintage."}],
	"bump": [
		[{"who": "knight", "text": "That tree came out of nowhere."}, {"who": "horse", "text": "My fault. Sorry, tree."}],
		[{"who": "knight", "text": "The forest conspires against me!"}],
		[{"who": "knight", "text": "Steady! I nearly dropped my dignity."}],
	],
	"buck_thrown": [{"who": "knight", "text": "TREACHERY!"}],
	"buck_landed": [{"who": "knight", "text": "I meant to dismount. Vigorously."}, {"who": "horse", "text": "Worth it."}],
	"buck_remount": [{"who": "knight", "text": "We shall speak of this later, Stormbreaker."}],
	"whinny_call": [{"who": "knight", "text": "Coming! COMING! Do not leave without me again!"}],
	"remount": [{"who": "knight", "text": "Right. Where were we? Winning, I think."}, {"who": "knight", "text": "Back in the saddle. The saddle missed me."}],
	"refuse": [
		[{"who": "knight", "text": "Hmph. You have no sense of occasion."}],
		[{"who": "knight", "text": "A lesser knight would call that cowardice. I call it tactics. YOUR tactics."}],
		[{"who": "knight", "text": "We could have had a ballad out of that."}],
	],
	"low_glory": [{"who": "knight", "text": "They will never put this in a ballad."}, {"who": "knight", "text": "I have something to prove. I can feel it. Here, in my prove-er."}],
	"high_glory": [{"who": "knight", "text": "I am magnificent today."}, {"who": "knight", "text": "Do you hear that, Stormbreaker? That is the sound of legend."}],
	"checkpoint_k": [{"who": "knight", "text": "A shrine! I shall pray. ...Done."}, {"who": "knight", "text": "Ah, a wayshrine. Bless this quest, and my hair."}],
	"checkpoint_h": [{"who": "horse", "text": "I will remember this spot. If it goes badly, we start again from here."}],
	"armor_lost": [{"who": "knight", "text": "My pauldron! That was a gift! From me!"}, {"who": "knight", "text": "It is only a dent!"}, {"who": "knight", "text": "I never liked that piece anyway."}],
	"stray": [{"who": "knight", "text": "The quest is THAT way, Stormbreaker. I think. Yes. That way."}],
	"whinny_idle": [{"who": "knight", "text": "Quite right. Well said."}, {"who": "knight", "text": "Yes, yes, I heard you."}],
}

## What the chronicle will say, next to what actually happened.
const DEEDS := {
	"gate": {"official": "Broke an enchanted gate with a single stern look", "actual": "Pudding kicked a latch"},
	"fence": {"official": "Leapt the paddock wall in full plate", "actual": "Pudding jumped a fence"},
	"chickens": {"official": "Routed a brood of cockatrices", "actual": "Jogged through some chickens"},
	"hens": {"official": "Captured a brood of cockatrices alive", "actual": "Pudding walked six hens home"},
	"hens_some": {"official": "Took most of a brood of cockatrices prisoner", "actual": "Pudding walked some hens home"},
	"scarecrow": {"official": "Slew a giant (lesser)", "actual": "Knocked over a scarecrow"},
	"bell": {"official": "Pierced a giant through the heart", "actual": "Rang the miller’s bell between sails"},
	"windmill": {"official": "Wrestled a four-armed giant to an honourable draw", "actual": "Rode into a windmill"},
	"bridge": {"official": "Flew across a bottomless chasm", "actual": "Pudding jumped a hole in a bridge"},
	"ford": {"official": "Parted the river by force of will", "actual": "Walked across the shallow bit"},
	"dunk": {"official": "Battled a river spirit beneath the waves", "actual": "Fell in"},
	"swim": {"official": "Swam a raging torrent in full plate", "actual": "Held on while Pudding did the swimming"},
	"bandits": {"official": "Defeated three brigands in single combat", "actual": "Pudding kicked them"},
	"clean": {"official": "Was never once touched by a foe", "actual": "Pudding hopped out of the way"},
	"barricade": {"official": "Tore down the brigands’ fortress", "actual": "Pudding kicked some sticks"},
	"barricade_jump": {"official": "Leapt the brigands’ fortress in one bound", "actual": "Pudding jumped some sticks"},
	"barricade_ram": {"official": "Charged the fortress gates head-on", "actual": "Rode into a pile of sticks"},
	"sneak": {"official": "Outflanked the brigands with cunning", "actual": "Went around"},
	"bucked": {"official": "Performed a tactical dismount", "actual": "Was thrown off for his own good"},
}
