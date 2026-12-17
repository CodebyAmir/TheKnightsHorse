# The words for everything beside the road: the hurdles, the two cut-throughs, Sir Osric's
# small detours and the travellers who want a favour. Same format as lines.gd.
# K = Sir Osric (out loud, always). H = Pudding (thoughts only).
# Use as:  const RoadLinesM = preload("res://scripts/game/lines_road.gd")
extends RefCounted

const LINES := {
	# --- hurdles: a whole line cleared without a touch (one exchange for each line)
	"line_clear": [
		[{"who": "knight", "text": "Three in a row! I meant to do that."}, {"who": "horse", "text": "You shut your eyes at the second one."}],
		[{"who": "knight", "text": "Flawless! Somebody should have been watching."}, {"who": "horse", "text": "I was there. I was most of it."}],
		[{"who": "knight", "text": "And THAT is how one arrives at a village."}, {"who": "horse", "text": "He lost a stirrup at the wall. I am not going back for it."}],
	],
	"line_broken": [
		[{"who": "knight", "text": "We shall call that one a reconnaissance."}],
		[{"who": "knight", "text": "I was only looking at them. Sternly."}],
	],

	# --- cut-throughs
	"orchard": [
		{"who": "knight", "text": "An orchard! I hereby requisition it. For the Crown."},
		{"who": "horse", "text": "The sign says no scrumping. I cannot read. Convenient."},
	],
	"bank": [
		{"who": "knight", "text": "Behold the river! It knows what it did."},
		{"who": "horse", "text": "It is a river. It did what rivers do. Somebody has left their lunch."},
	],

	# --- Sir Osric's small detours
	"pail_urge": [
		{"who": "knight", "text": "TREASURE! See how it gleams! Unguarded, on a post!"},
		{"who": "horse", "text": "A bucket. Harmless. It is hardly out of our way."},
	],
	"pail_win": [
		{"who": "knight", "text": "The lost Chalice of Saint Somebody! With a handle! The rare kind!"},
		{"who": "horse", "text": "It is a milk pail. He is wearing most of the milk."},
	],
	"pail_skip": [{"who": "knight", "text": "Fine. Leave a fortune on a post. See if I care. I care."}],

	"hive_urge": [
		{"who": "knight", "text": "A golden helm! Abandoned by some lesser knight. I shall try it on!"},
		{"who": "horse", "text": "It is humming. Helmets do not hum. I vote no."},
	],
	"hive_stung": [
		{"who": "knight", "text": "IT BITES! THE HELM BITES!"},
		{"who": "horse", "text": "Bees. I did vote."},
	],
	"hive_skip": [
		{"who": "knight", "text": "Somebody else will be wearing that helm by nightfall."},
		{"who": "horse", "text": "Somebody else is welcome to it."},
	],

	"goose_urge": [
		{"who": "knight", "text": "A DRAGON! White as death, down by the water! It has seen us!"},
		{"who": "horse", "text": "A goose. Worse than a dragon, honestly, but shorter."},
	],
	"goose_win": [
		{"who": "npc", "text": "HONK.", "name": "The Dragon"},
		{"who": "knight", "text": "It breathes... NOISE! Fall back! Tactically!"},
		{"who": "horse", "text": "The first sensible order he has given all day."},
	],
	"goose_skip": [{"who": "knight", "text": "The dragon lives. On your head be it, Stormbreaker."}],

	# --- travellers
	"hat_hail": [
		{"who": "npc", "text": "You there! Tall one! My hat has gone up the hawthorn and it will not listen to reason.", "name": "Old Marge"},
		{"who": "knight", "text": "Fear not, madam. I shall CLIMB."},
		{"who": "horse", "text": "He needs a block to climb me. Jump under the branch. His helmet can do the reaching."},
	],
	"hat_done": [
		{"who": "knight", "text": "Plucked from the very heavens!"},
		{"who": "npc", "text": "Your horse jumped. You hit it with your head.", "name": "Old Marge"},
		{"who": "knight", "text": "With my HELM. Deliberately."},
		{"who": "npc", "text": "There is an apple for the horse. You would only drop it.", "name": "Old Marge"},
	],

	"lamb_hail": [
		{"who": "npc", "text": "Mister! MISTER! Dumpling has gone off by the thistles and she will not come for me!", "name": "Tam"},
		{"who": "knight", "text": "A lost soul! I shall command it. RETURN, BEAST!"},
		{"who": "horse", "text": "Sheep walk away from horses. Get round behind her and stroll. I will do the strolling."},
	],
	"lamb_done": [
		{"who": "knight", "text": "Shepherded by my voice alone."},
		{"who": "npc", "text": "Your horse did it. You were shouting at a bush.", "name": "Tam"},
		{"who": "knight", "text": "My horse is an extension of my will."},
		{"who": "horse", "text": "News to both of us. The child has left me an apple."},
	],

	"cart_hail": [
		{"who": "npc", "text": "Brigands had the mule. Left me the cart, on account of the wheel. It is in a rut, and so, frankly, am I.", "name": "Odo the Pedlar"},
		{"who": "knight", "text": "Stand back, good man! I shall LIFT it."},
		{"who": "horse", "text": "He cannot lift his own leg over me. One good kick at the tailboard should do."},
	],
	"cart_rocked": [{"who": "npc", "text": "She moved! Again, same place!", "name": "Odo the Pedlar"}],
	"cart_done": [
		{"who": "knight", "text": "Freed, by knightly strength!"},
		{"who": "npc", "text": "I watched the horse do it.", "name": "Odo the Pedlar"},
		{"who": "knight", "text": "I was supervising the horse."},
		{"who": "npc", "text": "Then the nosebag is for the horse. You may have my thanks.", "name": "Odo the Pedlar"},
	],
}

## What the chronicle will say, next to what actually happened (shown with lines.gd's DEEDS).
const DEEDS := {
	"road_line": {"official": "Cleared a course of hurdles without a stumble", "actual": "Pudding jumped. He shut his eyes"},
	"road_orchard": {"official": "Requisitioned an orchard for the Crown", "actual": "Pudding ate somebody’s apples"},
	"road_bank": {"official": "Surveyed the river he had conquered", "actual": "Looked at some water"},
	"road_pail": {"official": "Recovered the Chalice of Saint Somebody", "actual": "Found a milk pail"},
	"road_hive": {"official": "Wrestled a golden helm from its guardians", "actual": "Put his head near a beehive"},
	"road_goose": {"official": "Faced a white dragon and withdrew in good order", "actual": "Was chased off by a goose"},
	"road_hat": {"official": "Plucked a lady’s hat from the heavens", "actual": "Hit a hat with his head while Pudding jumped"},
	"road_lamb": {"official": "Shepherded a lost lamb by voice alone", "actual": "Pudding walked behind a sheep"},
	"road_cart": {"official": "Freed a pedlar’s cart by knightly strength", "actual": "Pudding kicked it. Twice"},
}
