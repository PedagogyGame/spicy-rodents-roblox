--!strict
-- ReplicatedStorage.Shared.Speech.Lines
-- Every short line a townsperson can say in a speech bubble, grouped by situation (owner 2026-11-10:
-- "make sure some of the people say, oh my god, its one of those squirrels again, and various other
-- phrases of concern"). Data only. The lines are mild rewrites of v5.4's (humans_actors §7.2-§7.4,
-- §11; hospital_police_infection §7.5): the only strong phrase allowed is "Oh my god" (brief v2 §15
-- mild rating; tests/unit/speech.spec.luau holds the banned-word list and the 60-character limit).
-- Situations: spotting (a person sees the Spicy Rodent or an infected squirrel), fleeing (running
-- from it), bitten (the victim, at the bite), witness (someone who saw a bite), bystander (in the
-- crowd at a scene), patient (the victim on the ground), symptoms (the delayed tell), crew (the
-- ambulance crew at the patient), nurse (the nurse at the bedside of a patient in a hospital bed), cured (leaving the hospital),
-- helperCheck, helperCall, helperComfort, helperWave, helperStep (owner D55: the one bystander who comes over to a bitten
-- person on the ground: checks on them, phones for help, comforts them, waves the ambulance in, steps back for the
-- crew), doctor (the doctor at the bedside), recovering (the patient sitting up once cured), rafters (people in the bowling alley who notice a
-- squirrel in the rafters over the lanes), drain (someone who saw a squirrel go down a storm drain, BRIEF_ADDENDUM
-- D8), stakeout (the officer standing over the grate the rodent went down); overhead (a person in town who looks up
-- and sees a squirrel stalking above them on a wire, fence, branch or roof edge: Stealth/OverheadWatch, owner playtest
-- 2026-11-19), overheadUneasy (a creep lingering over them: they feel watched), overheadReply (the neighbour they told answers), overheadWary (keeping an eye on it: stepping back,
-- calling others over), overheadLost (it has gone from sight). The one who points it out names the place only when it
-- is so (review of the overhead watch, L5): overheadWire, overheadFence, overheadTree, overheadRoof by what it is on
-- (Server/Stealth/OverheadService.SURFACE), the plain "overhead" lines anywhere else; no line says how it moves.
-- An ordinary squirrel (owner D21, Server/Wildlife/TownSquirrels) frightens nobody: squirrelNear is the friendly word
-- someone now and then has for one going by; jumpedAt is the yelp of someone it jumped right on or at (a start, never
-- an alarm: no line calls anyone or tells anyone to run). rideClose is someone hopping out of the way of a shared little
-- vehicle, bumped someone it bumped into (owner D29: surprised, never hurt).
-- Interface: GROUPS { [situation]: { string } }; SITUATIONS { string } (stable order); THE_LINE;
--   all() -> { string }; of(situation) -> { string }
-- Pure. No side effects on require.

local Lines = {}

-- The line the owner asked for by name.
Lines.THE_LINE = "Oh my god, it's one of those squirrels again!"

Lines.GROUPS = table.freeze({
	spotting = table.freeze({
		Lines.THE_LINE,
		"Oh no! It's one of those squirrels!",
		"Is that squirrel... red?",
		"Look out! The spicy one is back!",
		"I told you about those squirrels!",
		"What is WRONG with that squirrel?!",
		"Everybody watch your ankles!",
		-- owner D51 (2026-12-17): "oh no, its that squirrel, oh my, and what in the world, ... its that crazy
		-- squirrel, no, zombie squirrel"
		"Oh no, it's that squirrel!",
		"Oh my!",
		"What in the world?!",
		"Look out! It's that crazy squirrel!",
		"No! Zombie squirrel!",
	}),
	fleeing = table.freeze({
		"Run! Get inside!",
		"Nope. Nope. Nope!",
		"Not today, squirrel!",
		"Stay away from me!",
		"Somebody do something!",
		-- owner D51: "everybody run, watch out, ... it's going to get us all!"
		"Everybody run!",
		"Watch out!",
		"It's going to get us all!",
	}),
	bitten = table.freeze({
		"Ow! Get off me!",
		"Yikes! A squirrel!",
		"Shoo! Shoo!",
		"My ankle!",
		"Somebody call the police!",
		"Not again!",
		"Why is it RED?!",
		"Help! Spicy rodent!",
	}),
	witness = table.freeze({
		"That squirrel just bit someone!",
		"Call an ambulance!",
		"Look out! Get inside!",
		"Get away from it!",
	}),
	bystander = table.freeze({
		"Somebody call an ambulance!",
		"Stay back, it might still be here!",
		"Is that another squirrel bite?",
		"Give them some room!",
		"Are they going to be okay?",
		"That's the third one this week!",
	}),
	patient = table.freeze({
		"Ow! My knee!",
		"Ohhh... that really hurts.",
		"I need a doctor!",
		"Somebody help me, please!",
	}),
	symptoms = table.freeze({
		"I don't feel so good...",
		"Why is everything so... spicy?",
		"I need to get to the hospital.",
		"My eyes are burning!",
	}),
	crew = table.freeze({
		"We are here. Give us some room, please.",
		"Can you hear me? Stay still.",
		"Keep the path clear, please.",
		"Off to the hospital with you.",
	}),
	-- the nurse at the bedside of a patient in a hospital bed (owner D46: staff round the bed, the cure moment)
	nurse = table.freeze({
		"You're in good hands now.",
		"Let's have a look at you.",
		"Rest now. The treatment is working.",
		"Nearly there. How do you feel?",
	}),
	cured = table.freeze({
		"I feel so much better!",
		"Good as new. Thank you, nurse!",
		"No more squirrels for me.",
	}),
	-- owner D55: the one bystander who comes over to a bitten person on the ground and stays with them
	helperCheck = table.freeze({
		"Hey, are you okay? Can you hear me?",
		"Don't try to get up. I'm right here.",
		"Whoa, easy. Let me take a look.",
		"Are you hurt? Where did it get you?",
	}),
	helperCall = table.freeze({
		"Hello? We need an ambulance, please hurry!",
		"Someone's been bitten. Yes, they're awake.",
		"Hi, yes, a squirrel bite. Please send help!",
		"They're sitting down. Okay, I'll stay with them.",
	}),
	helperComfort = table.freeze({
		"Help is on the way. Just breathe.",
		"Stay with me. You're doing great.",
		"The ambulance is coming. Hang in there.",
		"I'm not going anywhere.",
	}),
	helperWave = table.freeze({
		"Over here! Over here!",
		"This way! They're right here!",
		"Here! Thank goodness you came.",
	}),
	helperStep = table.freeze({
		"They're all yours. Thank you!",
		"I'll give you some room.",
		"Take good care of them.",
	}),
	-- owner D55: the doctor at the bedside, and the patient sitting up once the treatment has worked
	doctor = table.freeze({
		"Let me listen to your chest.",
		"The fever is coming down nicely.",
		"You'll be on your feet in no time.",
		"Good. Keep the drip going, please.",
	}),
	recovering = table.freeze({
		"I think I can sit up now.",
		"Whoa. Much better.",
		"Is it over? I feel so much lighter.",
	}),
	-- people in the bowling alley's lane hall who notice a squirrel in the rafters (Stealth/RafterWatch, addendum D9)
	rafters = table.freeze({
		"Is that a squirrel up there?",
		"There's a squirrel in the rafters!",
		"Look, up in the beams!",
		"Something's running across the ceiling!",
	}),
	drain = table.freeze({
		"Where did it go?",
		"Did that squirrel just go into the sewer?",
		"I am NOT following it down there.",
		"It's gone down a grate!",
	}),
	stakeout = table.freeze({
		"It went down the drain!",
	}),
	-- town people who look up and see a squirrel stalking overhead (Stealth/OverheadWatch; owner 2026-11-19: "awareness
	-- and discussion and chatter, if i ... am prowling and stalking from above on a powerline or branch")
	overhead = table.freeze({
		"Look! Up there!",
		"Wait, is that a squirrel up there?",
		"Don't look now, but there's a squirrel above us.",
		"That squirrel is following us...",
		"Why is that squirrel staring at me?",
		"Hey, is that the red one? Up there!",
	}),
	-- ... the same, on what it is on
	overheadWire = table.freeze({
		"Look! Up on the wire!",
		"Wait, is that a squirrel on the power line?",
		"There's a squirrel on the power line!",
		"Hey, is that the red one? On the wire!",
	}),
	overheadFence = table.freeze({
		"Up there! On the fence!",
		"There's a squirrel on that fence!",
		"Hey, is that the red one? On the fence!",
		"Look, on top of the fence!",
	}),
	overheadTree = table.freeze({
		"Hey, is that the red one? Up in the tree!",
		"There's a squirrel in that tree!",
		"Look! Up in the branches!",
		"Something's up in that tree...",
	}),
	overheadRoof = table.freeze({
		"Look! Up on the roof!",
		"There's a squirrel on that roof!",
		"Hey, is that the red one? On the roof!",
		"Up there, on the edge of the roof!",
	}),
	-- a creep lingering over them: they feel watched before they see anything
	overheadUneasy = table.freeze({
		"Did you hear something?",
		"Something's up there...",
		"I feel like I'm being watched.",
		"Was that a rustle up there?",
		"Hmm. Funny feeling about this street.",
		"Is something following us?",
	}),
	overheadReply = table.freeze({
		"Where? Oh! I see it.",
		"Don't make eye contact.",
		"It's just sitting there. Watching.",
		"Keep walking. Slowly.",
		"I'm not standing under that.",
		"Is it red? Please say it isn't red.",
		"Wow. It really is looking at us.",
	}),
	overheadWary = table.freeze({
		"Everybody, look up! Squirrel!",
		"Watch out below!",
		"Step back, folks. Give it room.",
		"I'm keeping my eye on you, squirrel.",
		"Come on down, I dare you.",
		"Stay out from under it!",
	}),
	overheadLost = table.freeze({
		"Where'd it go?",
		"It was right there a second ago.",
		"I lost it. Did you see where it went?",
		"Huh. Gone.",
		"Is it still up there somewhere?",
		"I don't see it anymore.",
	}),
	-- an ordinary squirrel going by: a friendly word now and then (owner D21: nobody runs from a regular squirrel)
	squirrelNear = table.freeze({
		"Aw, a squirrel.",
		"Hello, little one.",
		"Look at that fluffy tail!",
		"Busy day, squirrel?",
		"Cute little thing.",
		"Mind the road, little guy.",
		"Well, hello there.",
		"Off to find some acorns?",
	}),
	-- ... and one that jumped right on them or at them: a yelp, then they carry on
	jumpedAt = table.freeze({
		"Whoa!",
		"Yikes! You made me jump!",
		"Hey! Watch it, squirrel!",
		"Eek!",
		"Oh! Goodness, you startled me!",
		"Hey! Not on me!",
		"Whoa there, little guy!",
	}),
	-- the town's shared little vehicles (owner D29, Server/Vehicles/RideBumps): someone who hops out of the way of one ...
	rideClose = table.freeze({
		"Whoa! Careful!",
		"Hey, slow down!",
		"Coming through, are we?",
		"Watch where you're going!",
		"Yikes, that was close!",
		"Easy there, speedy!",
	}),
	-- ... and someone it bumped into: a surprised word, never hurt
	bumped = table.freeze({
		"Oof!",
		"Whoa! I'm okay, I'm okay.",
		"Hey! Watch it!",
		"Oops-a-daisy!",
		"Well, that was a surprise!",
		"Ow! Mind the people!",
	}),
}) :: { [string]: { string } }

Lines.SITUATIONS = table.freeze({
	"spotting",
	"fleeing",
	"bitten",
	"witness",
	"bystander",
	"patient",
	"symptoms",
	"crew",
	"nurse",
	"cured",
	"helperCheck",
	"helperCall",
	"helperComfort",
	"helperWave",
	"helperStep",
	"doctor",
	"recovering",
	"rafters",
	"drain",
	"stakeout",
	"overhead",
	"overheadWire",
	"overheadFence",
	"overheadTree",
	"overheadRoof",
	"overheadUneasy",
	"overheadReply",
	"overheadWary",
	"overheadLost",
	"squirrelNear",
	"jumpedAt",
	"rideClose",
	"bumped",
})

function Lines.of(situation: string): { string }
	return Lines.GROUPS[situation] or {}
end

-- Every line, in situation order.
function Lines.all(): { string }
	local out = {}
	for _, s in Lines.SITUATIONS do
		for _, line in Lines.GROUPS[s] do
			table.insert(out, line)
		end
	end
	return out
end

return Lines
