# Everything said at home: Sir Osric (out loud, always), his squire (the player: dry, and
# short), and Pudding (thoughts only; horses are discreet).
# Same shape as scripts/game/lines.gd: a Line is {"who", "text"} and a pool is a list of
# exchanges (each a list of Lines). "{name}" becomes the squire's name when it is said.
#   who: "knight" (Sir Osric) | "squire" | "horse" (Pudding)
# Use as:  const LinesHome = preload("res://scripts/survival/lines_home.gd")
extends RefCounted

const K := "knight"
const S := "squire"
const H := "horse"


static func l(who: String, text: String) -> Dictionary:
	return {"who": who, "text": text}


const LINES := {
	"intro": [[
		{"who": "knight", "text": "Behold, {name}! Our lands! Granted by Lord Ashby himself, for services to the realm."},
		{"who": "squire", "text": "For leaving the realm, I think he said. Quickly."},
		{"who": "knight", "text": "A keep here. A great hall there. Stables for Stormbreaker. I shall supervise."},
		{"who": "horse", "text": "Pudding. It is still Pudding. I will be in the field, eating it."},
		{"who": "knight", "text": "Start with a fire. A knight thinks better by a fire. Then a bed. Then the great hall. Chop chop!"},
	]],

	# --- he notices what you built, and how much of it was his idea
	"built_campfire": [
		[{"who": "knight", "text": "FIRE! Man's oldest friend. I discovered it, in a sense. Just now. Over here."}],
		[{"who": "knight", "text": "A hearth! Every great house begins with a hearth. Mine began with this one."}, {"who": "squire", "text": "I lit it."}, {"who": "knight", "text": "Under my direction."}],
	],
	"built_bedroll": [
		[{"who": "knight", "text": "A bedroll. Spartan. Monastic. I shall let you have it, since I prefer the ground. Heroes do."}],
		[{"who": "knight", "text": "Sleep well, squire. I shall keep watch."}, {"who": "horse", "text": "He will be asleep before you are."}],
	],
	"built_bed": [
		[{"who": "knight", "text": "A BED. With legs! We are practically nobility. We ARE nobility. I am, anyway."}],
		[{"who": "knight", "text": "I shall test it for you. Someone must. Tradition."}],
	],
	"built_chest": [
		[{"who": "knight", "text": "A treasury! Put the treasure in it. When we have treasure. Put the sticks in it for now."}],
		[{"who": "knight", "text": "A strongbox. Excellent. I shall keep my letters of commendation in there. Both of them."}],
	],
	"built_workbench": [
		[{"who": "knight", "text": "A workshop! Now you can make things. I shall think of things for you to make."}],
		[{"who": "knight", "text": "Every armoury starts with a table. I read that. Or I said it. It is true either way."}],
	],
	"built_drying_rack": [
		[{"who": "knight", "text": "Ah, a banner rack. Very martial. Why is there a hide on it?"}, {"who": "squire", "text": "It is a drying rack."}, {"who": "knight", "text": "A martial drying rack."}],
	],
	"built_stable": [
		[{"who": "knight", "text": "A stable for Stormbreaker! A warhorse must have a war-house."}, {"who": "horse", "text": "A roof. Hay. Nobody shouting. I may never leave."}],
		[{"who": "knight", "text": "Look, Stormbreaker! Your own fortress. Much like mine, but for horses."}, {"who": "horse", "text": "Pudding."}],
	],
	"up_stable": [
		[{"who": "knight", "text": "Improvements to the war-house! Stormbreaker will be the envy of every horse in the county."}, {"who": "horse", "text": "There are two horses in the county. The other one is a donkey."}],
		[{"who": "horse", "text": "A trough. A real trough. I take back about a third of what I have thought about you."}],
	],
	"built_palisade": [
		[{"who": "knight", "text": "Fortifications! Let the brigands come. Through the gap, ideally, where I can see them."}],
		[{"who": "knight", "text": "A wall of spears, laid flat and stood up. Terrifying. I designed the pointy end."}],
		[{"who": "knight", "text": "Good. Another bit of wall. Soon we shall have enough to go all the way round."}, {"who": "squire", "text": "That is how walls work, yes."}],
	],
	"built_gate": [
		[{"who": "knight", "text": "A gate! Now we can keep people out, and let me in. The essentials."}],
	],
	"up_palisade": [
		[{"who": "knight", "text": "STONE! The wall is stone now. Like a real castle. A very short, very long castle."}],
	],
	"built_well": [
		[{"who": "knight", "text": "A well! Water whenever we like. We are basically a town. I am basically a mayor."}],
		[{"who": "knight", "text": "Fresh water. Splendid. I was getting tired of the pond. It was getting tired of me."}],
	],
	"built_forge": [
		[{"who": "knight", "text": "A FORGE! At last! Make me a sword. A bigger one. With a name already on it."}],
		[{"who": "knight", "text": "The ring of hammer on anvil! The music of knighthood. Do not do it before noon."}],
	],
	"built_saddler": [
		[{"who": "knight", "text": "A saddler's bench. Stormbreaker shall have barding fit for a tournament."}, {"who": "horse", "text": "I shall have a nap fit for a tournament."}],
	],
	"built_watchtower": [
		[{"who": "knight", "text": "A tower! I shall climb it at once and survey my lands. ...After lunch. After the stairs are explained to me."}],
	],
	"built_lantern": [
		[{"who": "knight", "text": "Light! Now the dragons can see how splendid it all is."}],
		[{"who": "knight", "text": "Another lantern. Good. A well-lit camp keeps out the night, and the dark, and things in the dark."}],
	],
	"built_throne": [
		[{"who": "knight", "text": "A THRONE. Oh, {name}. Oh, it is perfect. I shall never stand again."}, {"who": "horse", "text": "That was the plan."}],
	],
	"built_house": [
		[{"who": "knight", "text": "The MANOR! Four walls, a roof, and a door that shuts! Mother, if only you could see me now. Behind this door."}],
	],
	"built_other": [
		[{"who": "knight", "text": "Splendid! Exactly where I would have put it."}],
		[{"who": "knight", "text": "Yes. Good. Another triumph for the house of Osric."}],
		[{"who": "knight", "text": "I had that idea first. In my head. You were not to know."}],
	],
	"repaired": [
		[{"who": "knight", "text": "As good as new! Better. It has a history now."}],
		[{"who": "knight", "text": "Mended. That is what I would have done, if I knew how."}],
	],

	# --- you come home with something
	"bring_wood": [
		[{"who": "knight", "text": "Timber! For the great hall. Or the fire. Or the great fire in the great hall."}],
		[{"who": "knight", "text": "You have brought trees. Most of a forest, by the look of you. Good. Keep going."}],
	],
	"bring_stone": [
		[{"who": "knight", "text": "Masonry! The bones of every castle. Put it there. No, there. No, the first place."}],
		[{"who": "knight", "text": "Rocks. A great many rocks. I shall tell people we quarried them. We did, in a way. You did."}],
	],
	"bring_ore": [
		[{"who": "knight", "text": "Iron in the rough! Treat it gently, it will be my sword one day."}],
	],
	"bring_meat": [
		[{"who": "knight", "text": "MEAT. You hunted? On your own? With MY knife?"}, {"who": "squire", "text": "It is my knife."}, {"who": "knight", "text": "Which I gave you. In spirit."}],
		[{"who": "knight", "text": "Venison! Or wolf. Or boar. Whatever it was, I would have slain it faster."}],
	],
	"bring_rare": [
		[{"who": "knight", "text": "From the deep wood? You went to the DEEP WOOD? Without me? Brave. Reckless. I am so proud of what I taught you."}],
	],
	"bring_generic": [
		[{"who": "knight", "text": "Spoils of the expedition! Lay them out. I shall decide which are mine."}],
		[{"who": "knight", "text": "Back, and laden! Like a pack mule. A noble pack mule. The noblest."}, {"who": "horse", "text": "I am right here."}],
	],

	# --- coming home, empty-handed or after a while
	"welcome": [
		[{"who": "knight", "text": "{name}! You are back! I was not worried. I was guarding."}],
		[{"who": "knight", "text": "Ah, there you are. Nothing happened. I handled it."}],
		[{"who": "knight", "text": "Welcome home, squire! The camp is exactly as you left it. I made sure of that by not touching anything."}],
		[{"who": "knight", "text": "Report, squire! Where have you been, what did you slay, and did you bring me anything?"}],
	],
	"welcome_night": [
		[{"who": "knight", "text": "Out after dark! Foolhardy. Heroic. Do it again and I shall be cross."}],
		[{"who": "knight", "text": "There you are. I heard wolves. I told them to go away. They went. You are welcome."}],
	],
	"welcome_died": [
		[{"who": "knight", "text": "You were gone a while. I kept the fire going. In spirit."}],
		[{"who": "knight", "text": "You look dreadful. Did you lose? You must not lose. It reflects on me."}],
		[{"who": "knight", "text": "Back from the dead! I did that once. Well, a long nap. Similar."}],
	],

	# --- small talk at home
	"idle": [
		[{"who": "knight", "text": "When the great hall is built, we shall have a feast. I shall give a speech. Several speeches."}],
		[{"who": "knight", "text": "Lord Ashby said this land was very promising. He laughed when he said it. A jolly man."}],
		[{"who": "knight", "text": "I have been thinking about a coat of arms. A horse, rampant. Or sitting. Whatever horses do."}, {"who": "horse", "text": "Eating."}],
		[{"who": "knight", "text": "Squire, if anyone asks, I built all of this. You held the other end of things."}],
		[{"who": "knight", "text": "I have composed a ballad about our home. It goes: Ooooh. That is all of it so far."}],
		[{"who": "knight", "text": "A knight's work is never done. That is why I pace it."}],
		[{"who": "knight", "text": "I counted the sticks in the chest. There are a great many. Well done. I think."}],
		[{"who": "knight", "text": "Do you know, I have not been bored once since we got here. I have been VERY busy watching."}],
		[{"who": "knight", "text": "I tried to chop a tree earlier. The tree won. We have agreed not to speak of it."}],
		[{"who": "knight", "text": "This would all go faster if you were taller. Have you considered it?"}],
		[{"who": "knight", "text": "Stormbreaker looked at me in a funny way. Do horses plot?"}, {"who": "horse", "text": "Yes."}],
		[{"who": "knight", "text": "Think of the songs, {name}! A knight, a squire, and a horse, who built a home out of nothing. Mostly me."}],
	],
	"idle_night": [
		[{"who": "knight", "text": "Night. The time of wolves, owls, and knights who do not want to be out in it."}],
		[{"who": "knight", "text": "Keep the fire high, squire. It frightens the darkness. And me less."}],
		[{"who": "knight", "text": "If you hear a scream in the night, it is not me. It is an owl that sounds like me."}],
	],
	"talk": [
		[{"who": "knight", "text": "Yes, squire? Speak up. A knight's ears are tuned for trumpets."}],
		[{"who": "knight", "text": "Not now, I am contemplating. Fine, now. What is it?"}],
		[{"who": "knight", "text": "You have the look of someone with a question. The answer is: courage. That is usually it."}],
		[{"who": "knight", "text": "Carry on, carry on. You are doing marvellously. I can tell by how tired you look."}],
	],
	"hungry": [
		[{"who": "knight", "text": "You look peaky, {name}. Have you tried eating? I find it helps."}],
		[{"who": "knight", "text": "Eat something, squire. I cannot have a squire fainting. It looks bad for the knight."}],
	],
	"morning": [
		[{"who": "knight", "text": "Good morning! Another glorious day of me."}],
		[{"who": "knight", "text": "Up, squire! The sun is shining, the birds are singing, and nothing has eaten us. A fine start."}],
		[{"who": "knight", "text": "I slept like a hero. Badly, in armour."}],
	],
	"sleep": [
		[{"who": "knight", "text": "Rest, squire. I shall stand watch."}, {"who": "horse", "text": "He is already snoring."}],
		[{"who": "knight", "text": "Goodnight! Wake me if there is glory."}],
		[{"who": "knight", "text": "To bed. Tomorrow, we build greatness. Or a fence. Same thing, if you squint."}],
	],
	"no_sleep_raid": [
		[{"who": "knight", "text": "SLEEP? With brigands at the gate? ...Yes, all right, I was about to. But you must not."}],
	],

	# --- raids
	"raid_warn": [
		[{"who": "knight", "text": "Smoke on the hill road. Brigands, I expect. Or a very large bonfire. Either way, they are coming."}, {"who": "knight", "text": "Prepare the defences! I shall prepare a speech."}],
		[{"who": "knight", "text": "Torches in the trees, squire. Someone has heard about our wealth. Both chests of it."}],
		[{"who": "knight", "text": "Listen. Hooves, and shouting. Raiders, tonight. I shall be in charge of morale."}],
	],
	"raid_start": [
		[{"who": "knight", "text": "TO ARMS! To arms, {name}! Your arms! Mine are busy!"}],
		[{"who": "knight", "text": "HERE THEY COME! Hold the line! I shall hold this barrel!"}],
	],
	"raid_during": [
		[{"who": "knight", "text": "I am guarding the inside of this barrel! Nobody gets in!"}],
		[{"who": "knight", "text": "Left! No, your other left! I am directing!"}],
		[{"who": "knight", "text": "Mind the walls, squire, they were expensive! Mind yourself too, I suppose."}],
		[{"who": "knight", "text": "I would help but my sword arm has a cramp. Since Tuesday."}],
	],
	"raid_won": [
		[{"who": "knight", "text": "VICTORY! They fled before us! Before me, mostly. You were also there."}],
		[{"who": "knight", "text": "And STAY out! ...Have they gone? Truly? Then I won."}],
	],
	"structure_lost": [
		[{"who": "knight", "text": "They have broken the {thing}! Fiends! Vandals! I was going to sit on that!"}],
		[{"who": "knight", "text": "Not the {thing}! We shall rebuild. You shall rebuild."}],
	],

	# --- errands
	"errand_done": [
		[{"who": "knight", "text": "Marvellous! Exactly what I asked for. Here, take this: a reward from the house of Osric."}],
		[{"who": "knight", "text": "You have done it! I knew you would. I told nobody, but I knew."}],
	],
	"errand_waiting": [
		[{"who": "knight", "text": "Any luck with my little task, squire? No rush. Some rush."}],
		[{"who": "knight", "text": "I have not forgotten my request. I wrote it on my hand. It is still there."}],
	],

	# --- the squire and the horse, to themselves
	"squire_overloaded": [
		[{"who": "squire", "text": "This is too much for one back. Pudding has two. Well, one, but bigger."}],
	],
	"squire_night_out": [
		[{"who": "squire", "text": "It is getting dark. Things with teeth will be out soon."}],
	],
	"horse_graze": [
		[{"who": "horse", "text": "Grass. The good kind. All of it is the good kind."}],
		[{"who": "horse", "text": "I will be here. Eating. Do not hurry."}],
	],
	"horse_bags": [
		[{"who": "horse", "text": "More? Fine. Put it on the left. The left is my better side."}],
		[{"who": "horse", "text": "I am a warhorse. Apparently I am also a cart."}],
	],
	"horse_whistle": [
		[{"who": "horse", "text": "Coming. At my own pace, which is called dignified."}],
		[{"who": "horse", "text": "Yes, yes. I heard. The whole valley heard."}],
	],
	"horse_down": [
		[{"who": "horse", "text": "No. No more of that. I am going home. You can walk."}],
	],
}

## Errands Sir Osric hands out. want: {item: n} to bring, or build: a kind to put up.
## reward: [[item, n], ...]. min_day: not before this day.
const ERRANDS := [
	{"id": "fire_story", "min_day": 1, "build": "campfire",
		"ask": [{"who": "knight", "text": "Squire! A knight cannot plan a castle without a fire to stare into. Build me a fire."}],
		"text": "Build a campfire", "reward": [["bread", 2]]},
	{"id": "mushrooms", "min_day": 1, "want": {"mushroom": 6},
		"ask": [{"who": "knight", "text": "Bring me six mushrooms, {name}. For my famous stew. It is famous. I have been told so. By me."}],
		"text": "Bring Sir Osric 6 mushrooms", "reward": [["stew", 1], ["herbs", 3]]},
	{"id": "wood_study", "min_day": 1, "want": {"wood": 25},
		"ask": [{"who": "knight", "text": "I require twenty-five logs for my study. It will be a pile of logs. I shall study it."}],
		"text": "Bring Sir Osric 25 wood", "reward": [["rope", 3], ["cloth", 2]]},
	{"id": "meat", "min_day": 2, "want": {"meat_cooked": 3},
		"ask": [{"who": "knight", "text": "A knight cannot live on bread and compliments, squire. Three cooked suppers. Meat. Large."}],
		"text": "Bring Sir Osric 3 cooked meat", "reward": [["bandage", 3], ["hide", 2]]},
	{"id": "throne", "min_day": 2, "build": "throne",
		"ask": [{"who": "knight", "text": "I have been sitting on a log, {name}. A LOG. A man of my rank needs a throne. Build one."}],
		"text": "Build Sir Osric a throne", "reward": [["leather", 3], ["coins", 20]]},
	{"id": "fangs", "min_day": 3, "want": {"fang": 6},
		"ask": [{"who": "knight", "text": "Six wolf fangs, squire. For a necklace. I shall say I pulled them out myself, with my teeth."}],
		"text": "Bring Sir Osric 6 fangs", "reward": [["iron", 3]]},
	{"id": "fish", "min_day": 3, "want": {"fish_raw": 5},
		"ask": [{"who": "knight", "text": "Bring me five fish. Raw. I shall do the cooking. I have seen it done."}],
		"text": "Bring Sir Osric 5 raw fish", "reward": [["coins", 15], ["iron", 2]]},
	{"id": "banner", "min_day": 3, "want": {"cloth": 4},
		"ask": [{"who": "knight", "text": "Every house needs a banner! Four lengths of cloth. I shall paint it. It will be a picture of me."}],
		"text": "Bring Sir Osric 4 cloth", "reward": [["torch", 3], ["coins", 10]]},
	{"id": "lanterns", "min_day": 4, "build": "lantern",
		"ask": [{"who": "knight", "text": "The camp is too dark at night, squire. Anyone could be anywhere. Put up a lantern."}],
		"text": "Put up a lantern post", "reward": [["resin", 4], ["cloth", 2]]},
	{"id": "ore_statue", "min_day": 5, "want": {"iron_ore": 10},
		"ask": [{"who": "knight", "text": "Ten loads of iron ore, {name}. For a statue. Of a knight. You may guess which."}],
		"text": "Bring Sir Osric 10 iron ore", "reward": [["sword", 1]]},
	{"id": "sunfruit", "min_day": 6, "want": {"fruit": 3},
		"ask": [{"who": "knight", "text": "They say sunfruit grows in the deep wood, where the trees are taller than churches. Bring me three. I am peckish."}],
		"text": "Bring Sir Osric 3 sunfruit", "reward": [["iron", 4], ["leather", 3]]},
]
