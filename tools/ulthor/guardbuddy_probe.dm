/// Included only by run_guardbuddy_checks.py.
GLOBAL_DATUM_INIT(ulthor_guardbuddy_probe, /datum/ulthor_guardbuddy_probe, new)

/datum/ulthor_guardbuddy_probe
	var/list/checks = list()

/datum/ulthor_guardbuddy_probe/New()
	..()
	INVOKE_ASYNC(src, PROC_REF(run_checks))

/datum/ulthor_guardbuddy_probe/proc/check(label, outcome)
	checks += list(list("check" = label, "passed" = !!outcome))
	log_world("Guardbuddy check: [label]: [outcome ? "pass" : "FAIL"]")
	return outcome

/datum/ulthor_guardbuddy_probe/proc/run_checks()
	UNTIL(SSatoms.initialized && SSair.initialized && SSticker.initialized)
	CONFIG_SET(flag/hub, FALSE)
	world.update_hub_visibility(FALSE)
	GLOB.master_mode = "extended"
	SSticker.force_start = TRUE
	SSticker.delay_end = TRUE
	var/deadline = world.time + 45 SECONDS
	while(!SSticker.HasRoundStarted() && world.time < deadline)
		sleep(1 SECONDS)
	try
		if(check("Ulthor extended round started", SSticker.HasRoundStarted()))
			test_cycle()
	catch(var/exception/error)
		check("Probe completed without an exception: [error]", FALSE)
	rustlib_file_write(json_encode(list("checks" = checks, "runtime_log" = GLOB.world_runtime_log)), "guardbuddy-result.json")

/datum/ulthor_guardbuddy_probe/proc/fit(obj/item/part, obj/item/guardbuddy_chassis/frame, mob/living/carbon/human/technician)
	technician.put_in_hands(part)
	frame.attackby(part, technician)
	return part.loc == frame

/datum/ulthor_guardbuddy_probe/proc/wait_for_dock(obj/machinery/guardbuddy_dock/dock, mob/living/simple_animal/bot/guardbuddy/bot)
	var/deadline = world.time + 65 SECONDS
	while(bot.on && world.time < deadline)
		sleep(0.5 SECONDS)
	return dock.on_pad(bot) && !bot.on

/datum/ulthor_guardbuddy_probe/proc/test_cycle()
	var/station_z = level_name_to_num(MAIN_STATION)
	var/turf/pad = locate(163, 178, station_z)
	var/turf/workbench = locate(163, 177, station_z)
	var/obj/machinery/guardbuddy_dock/dock = locate() in pad
	var/obj/machinery/mecha_part_fabricator/fabricator = locate() in locate(162, 175, station_z)
	if(!check("mapped dock and exosuit fabricator have station power", dock?.is_operational() && fabricator?.is_operational()))
		return
	var/mob/living/carbon/human/technician = new(workbench)
	technician.equipOutfit(/datum/outfit/job/roboticist)
	var/mob/living/carbon/human/crewmember = new(locate(162, 177, station_z))
	crewmember.equipOutfit(/datum/outfit/job/assistant)
	check("regular robotics ID grants dock access and assistant ID does not", dock.allowed(technician) && !dock.allowed(crewmember))

	var/datum/component/material_container/materials = fabricator.GetComponent(/datum/component/material_container)
	materials.insert_amount(30000, MAT_METAL)
	materials.insert_amount(5000, MAT_GLASS)
	var/turf/output = get_step(fabricator, fabricator.dir)
	for(var/id in list("guardbuddy_chassis", "guardbuddy_board", "basic_cell", "borg_l_arm", "borg_r_arm", "guardbuddy_lamp", "guardbuddy_announcer", "guardbuddy_hug_console"))
		var/datum/design/design = fabricator.local_designs.known_designs[id]
		if(!check("mechfab prints [id] with round-start research", design && fabricator.build_design(design)))
			return
		var/deadline = world.time + 30 SECONDS
		while(fabricator.being_built && world.time < deadline)
			sleep(0.5 SECONDS)
		if(!check("printing produced [id]", locate(design.build_path) in output))
			return

	var/obj/item/guardbuddy_chassis/frame = locate() in output
	frame.forceMove(pad)
	var/obj/item/guardbuddy_board/board = locate() in output
	var/obj/item/robot_parts/l_arm/left_arm = locate() in output
	var/obj/item/robot_parts/r_arm/right_arm = locate() in output
	var/obj/item/stock_parts/cell/cell = locate() in output
	var/obj/item/crowbar/crowbar = new(workbench)
	var/obj/item/screwdriver/screwdriver = new(workbench)
	if(!check("board, standard cell and left arm fit in sequence", fit(board, frame, technician) && fit(cell, frame, technician) && fit(left_arm, frame, technician)))
		return
	frame.crowbar_act(technician, crowbar)
	check("unfitting returns the exact left arm", !frame.arm && !QDELETED(left_arm) && left_arm.loc != frame)
	technician.drop_item_ground(left_arm)
	if(!check("right arm fits in the same chassis", fit(right_arm, frame, technician)))
		return
	frame.unit_name = "Ulthor Buddy"
	frame.screwdriver_act(technician, screwdriver)
	var/mob/living/simple_animal/bot/guardbuddy/bot = locate() in pad
	if(!check("assembled unit carries the selected name and the original cell and chassis", bot?.name == "Ulthor Buddy" && bot.cell == cell && bot.chassis == frame))
		return

	var/obj/item/guardbuddy_module/lamp/lamp = locate() in output
	var/obj/item/guardbuddy_module/announcer/announcer = locate() in output
	bot.attackby(technician.wear_id, technician)
	bot.screwdriver_act(technician, screwdriver)
	technician.put_in_hands(lamp)
	bot.attackby(lamp, technician)
	bot.screwdriver_act(technician, screwdriver)
	check("robotics ID and service panel install the printed lamp", !bot.locked && !bot.open && bot.tool_module == lamp)

	var/datum/tgui/dock_ui = new(technician, dock, "GuardbuddyDock")
	dock_ui.status = UI_INTERACTIVE
	var/datum/tgui/guest_ui = new(crewmember, dock, "GuardbuddyDock")
	guest_ui.status = UI_INTERACTIVE
	check("unauthorized pairing is declined", !dock.ui_act("pair", list(), guest_ui, guest_ui.state) && !dock.assigned)
	dock.ui_act("pair", list(), dock_ui, dock_ui.state)
	if(!check("dock UI pairs the assembled unit", dock.assigned == bot && bot.home_dock == dock))
		return
	dock.ui_act("program", list("program" = "patrol"), dock_ui, dock_ui.state)
	dock.ui_act("dispatch", list(), dock_ui, dock_ui.state)
	if(!check("dock dispatch activates the lamp and patrol assignment", bot.on && bot.light_on && bot.program == "patrol"))
		return
	var/starting_charge = cell.charge
	var/list/visited = list()
	var/list/cleanbot_visited = list()
	var/mob/living/simple_animal/bot/cleanbot/cleanbot = new(locate(163, 169, station_z))
	cleanbot.auto_patrol = TRUE
	var/deadline = world.time + 80 SECONDS
	while(bot.on && (length(visited) < 2 || length(cleanbot_visited) < 2) && world.time < deadline)
		for(var/obj/machinery/navbeacon/beacon in bot.loc)
			if(beacon.location in list("Fore Robotics West", "Fore Robotics East"))
				visited |= beacon.location
		for(var/obj/machinery/navbeacon/beacon in cleanbot.loc)
			if(beacon.location in list("Fore Robotics West", "Fore Robotics East"))
				cleanbot_visited |= beacon.location
		sleep(0.2 SECONDS)
	check("bot actually walks out of Robotics and reaches both linked corridor beacons", length(visited) == 2)
	check("stock Cleanbot reaches the same two beacons during Guardbuddy's patrol", length(cleanbot_visited) == 2)
	qdel(cleanbot)
	check("patrol draws charge from the installed cell", cell.charge < starting_charge)
	var/list/status = dock.ui_data(technician)
	check("dock reports patrol name, location, tool and assignment", status["name"] == bot.name && status["zone"] == get_area_name(bot) && status["tool"] == lamp.name && status["program"] == "patrol")
	dock.ui_act("recall", list(), dock_ui, dock_ui.state)
	if(!check("manual recall returns the unit to the pad", wait_for_dock(dock, bot)))
		log_world("Guardbuddy stopped at [COORD(bot)] with [bot.stop_reason]")
		return
	cell.charge = min(cell.charge, cell.maxcharge - 100)
	var/recalled_charge = cell.charge
	sleep(4 SECONDS)
	check("powered pad replenishes the same cell", cell.charge > recalled_charge)

	bot.screwdriver_act(technician, screwdriver)
	bot.crowbar_act(technician, crowbar)
	check("service returns the original lamp", !bot.tool_module && lamp.loc != bot)
	technician.drop_item_ground(lamp)
	technician.put_in_hands(announcer)
	bot.attackby(announcer, technician)
	bot.screwdriver_act(technician, screwdriver)
	check("annunciator fits in the original chassis", bot.tool_module == announcer && !bot.open)
	dock.ui_act("program", list("program" = "escort", "target" = crewmember.UID()), dock_ui, dock_ui.state)
	dock.ui_act("dispatch", list(), dock_ui, dock_ui.state)
	crewmember.forceMove(locate(162, 174, station_z))
	deadline = world.time + 30 SECONDS
	while(bot.on && !bot.Adjacent(crewmember) && world.time < deadline)
		sleep(0.5 SECONDS)
	check("escort follows an assigned assistant beyond the docking tile", bot.on && !dock.on_pad(bot) && bot.Adjacent(crewmember))
	check("annunciator sends one call and throttles an immediate repeat", bot.request_help(crewmember) && !bot.request_help(crewmember))
	cell.charge = cell.maxcharge * 0.2
	check("low battery recalls a working escort", wait_for_dock(dock, bot) && bot.stop_reason == "Low battery.")
	test_reagents(bot, technician, crewmember, screwdriver, crowbar)
	test_tool_catalog(fabricator)
	test_tool_effects(bot, technician, crewmember, screwdriver)
	test_orders(bot, technician, crewmember, dock, dock_ui)
	var/obj/item/circuitboard/guardbuddy_hug_console/hug_board = locate() in output
	test_events(bot, technician, crewmember, dock, dock_ui, hug_board)
	test_dock_failures(bot, dock)
	bot.forceMove(pad)
	technician.forceMove(workbench)
	bot.screwdriver_act(technician, screwdriver)
	bot.crowbar_act(technician, crowbar)
	bot.crowbar_act(technician, crowbar)
	bot.crowbar_act(technician, crowbar)
	check("disassembly returns the original frame, board and arm and releases the dock", QDELETED(bot) && !dock.assigned && frame.loc == pad && frame.board == board && frame.arm == right_arm && cell.loc != bot)

	qdel(dock_ui)
	qdel(guest_ui)

/datum/ulthor_guardbuddy_probe/proc/test_reagents(mob/living/simple_animal/bot/guardbuddy/bot, mob/living/carbon/human/technician, mob/living/carbon/human/crewmember, obj/item/screwdriver/screwdriver, obj/item/crowbar/crowbar)
	var/turf/pad = get_turf(bot)
	var/turf/open_floor = get_step(pad, SOUTH)
	technician.forceMove(get_step(open_floor, WEST))
	crewmember.forceMove(get_step(technician, WEST))
	var/obj/item/guardbuddy_module/reagent/medicator/medicator = new(open_floor)
	var/obj/item/guardbuddy_module/reagent/smoker/smoker = new(open_floor)
	var/obj/item/reagent_containers/cup/beaker/beaker = new(open_floor)
	var/obj/item/old_module = bot.remove_tool()
	check("removing previous tool preserves the original object", old_module && old_module.loc == pad)
	bot.screwdriver_act(technician, screwdriver)
	technician.put_in_hands(medicator)
	bot.attackby(medicator, technician)
	technician.put_in_hands(beaker)
	bot.attackby(beaker, technician)
	bot.screwdriver_act(technician, screwdriver)
	if(!check("docked service fits the same empty beaker inside Medicator", medicator.beaker == beaker && bot.tool_module == medicator && beaker.loc == medicator))
		return
	bot.set_assignment("standby", null)
	bot.cell.charge = bot.cell.maxcharge
	bot.dispatch()
	check("empty beaker refuses to fire", !bot.use_module(open_floor) && !beaker.reagents.total_volume && !!medicator.tool_error)
	beaker.reagents.add_reagent("water", 22)
	beaker.reagents.add_reagent("colorful_reagent", 11)
	check("out-of-range shot consumes no reagents", !bot.use_module(locate(1, 1, bot.z)) && beaker.reagents.total_volume == 33)
	check("Medicator spends one 10u portion on a shot at an empty tile", bot.use_module(open_floor) && round(beaker.reagents.total_volume, 0.1) == 23)
	check("immediate duplicate shot leaves the mixture untouched", !bot.use_module(open_floor) && round(beaker.reagents.total_volume, 0.1) == 23)
	check("shot preserves the two-to-one mixture ratio", round(beaker.reagents.get_reagent_amount("water") / beaker.reagents.get_reagent_amount("colorful_reagent"), 0.1) == 2)

	bot.turn_off()

	bot.screwdriver_act(technician, screwdriver)
	bot.crowbar_act(technician, crowbar)
	check("detached Medicator still owns the original beaker and remaining mixture", !bot.tool_module && beaker.loc == medicator && round(beaker.reagents.total_volume, 0.1) == 23)
	check("a late activation on the original unit cannot spend a detached module's mixture", !bot.use_module(open_floor) && round(beaker.reagents.total_volume, 0.1) == 23)
	var/mob/living/simple_animal/bot/guardbuddy/other = new(open_floor)
	other.locked = FALSE
	other.open = TRUE
	other.attackby(medicator, technician)
	check("loaded module transfers to another bot with the same beaker and residue", other.tool_module == medicator && medicator.beaker == beaker && round(beaker.reagents.total_volume, 0.1) == 23)
	other.crowbar_act(technician, crowbar)
	medicator.attack_self(technician)
	check("ejecting from the loose module returns the beaker with the exact residue", !medicator.beaker && beaker.loc != medicator && round(beaker.reagents.total_volume, 0.1) == 23)
	technician.drop_item_ground(medicator)
	smoker.attackby(beaker, technician)
	qdel(other)
	technician.put_in_hands(smoker)
	bot.attackby(smoker, technician)
	bot.screwdriver_act(technician, screwdriver)
	bot.dispatch()
	COOLDOWN_RESET(bot, tool_cycle)
	check("Smoker accepts the same beaker and emits one smoke cloud for 15u", smoker.beaker == beaker && bot.use_module(open_floor) && round(beaker.reagents.total_volume, 0.1) == 8)
	check("a chemical smoke effect appears at the bot", locate(/obj/effect/particle_effect/fluid/smoke/chem) in pad)
	check("immediate duplicate smoke request consumes no second portion", !bot.use_module(open_floor) && round(beaker.reagents.total_volume, 0.1) == 8)
	COOLDOWN_RESET(bot, tool_cycle)
	check("Smoker refuses an incomplete portion and keeps the remaining 8u", !bot.use_module(open_floor) && round(beaker.reagents.total_volume, 0.1) == 8 && !!smoker.tool_error)
	beaker.reagents.clear_reagents()
	check("Smoker also declines an empty beaker", !bot.use_module(open_floor) && !beaker.reagents.total_volume)
	bot.turn_off()


/datum/ulthor_guardbuddy_probe/proc/test_tool_catalog(obj/machinery/mecha_part_fabricator/fabricator)
	for(var/tech in list(RESEARCH_TREE_COMBAT, RESEARCH_TREE_MAGNETS, RESEARCH_TREE_PROGRAMMING, RESEARCH_TREE_BIOTECH))
		fabricator.local_designs.UpdateTech(tech, 3)
	fabricator.local_designs.RefreshResearch()
	for(var/id in list("guardbuddy_flash", "guardbuddy_taser", "guardbuddy_arc", "guardbuddy_medicator", "guardbuddy_smoker", "guardbuddy_pie", "guardbuddy_snowball", "guardbuddy_weapon_mount", "guardbuddy_bulletbuddy", "robuddy_guide_chassis", "guardbuddy_hug_token"))
		var/datum/design/design = fabricator.local_designs.FindDesignByID(id)
		check("mechfab offers [id] after the necessary research", design && (design.build_type & fabricator.allowed_design_types))

/datum/ulthor_guardbuddy_probe/proc/test_tool_effects(mob/living/simple_animal/bot/guardbuddy/bot, mob/living/carbon/human/technician, mob/living/carbon/human/target, obj/item/screwdriver/screwdriver)
	var/turf/pad = get_turf(bot)
	target.forceMove(get_step(pad, SOUTH))
	bot.set_assignment("standby", null)
	for(var/module_type in list(/obj/item/guardbuddy_module/flash, /obj/item/guardbuddy_module/taser, /obj/item/guardbuddy_module/arc, /obj/item/guardbuddy_module/launcher/pie, /obj/item/guardbuddy_module/launcher/snowball))
		bot.remove_tool()
		bot.screwdriver_act(technician, screwdriver)
		var/obj/item/guardbuddy_module/module = new module_type(get_turf(technician))
		technician.put_in_hands(module)
		bot.attackby(module, technician)
		bot.screwdriver_act(technician, screwdriver)
		bot.dispatch()
		COOLDOWN_RESET(bot, tool_cycle)
		check("[module.name] fits and applies its effect", bot.tool_module == module && bot.use_module(target))
		bot.turn_off()
		sleep(0.8 SECONDS)

	bot.remove_tool()
	var/obj/item/guardbuddy_module/weapon/mount = new(get_turf(technician))
	technician.put_in_hands(mount)
	var/obj/item/storage/box/enforcer_kit/issue = new(get_turf(technician))
	var/obj/item/gun/projectile/automatic/pistol/enforcer/pistol = locate() in issue
	var/factory_rounds = pistol?.get_ammo(TRUE, FALSE)
	check("station security kit supplies the Enforcer and its ammunition", pistol?.magazine && factory_rounds > 0)
	technician.put_in_hands(pistol)
	mount.attackby(pistol, technician)
	var/obj/item/guardbuddy_bulletbuddy/kit = new(get_turf(technician))
	technician.put_in_hands(kit)
	mount.attackby(kit, technician)
	check("weapon adapter retains the fitted gun, its magazine and the BulletBuddy kit", mount.weapon == pistol && mount.fabricator == kit && pistol?.magazine && pistol.get_ammo(TRUE, FALSE) == factory_rounds)
	bot.screwdriver_act(technician, screwdriver)
	bot.attackby(mount, technician)
	bot.screwdriver_act(technician, screwdriver)
	bot.dispatch()
	COOLDOWN_RESET(bot, tool_cycle)
	var/before_rounds = pistol?.get_ammo(TRUE, FALSE)
	check("mounted Enforcer fires a stocked round", mount.weapon == pistol && bot.use_module(target) && pistol.get_ammo(TRUE, FALSE) == before_rounds - 1)
	var/before_charge = bot.cell.charge
	check("BulletBuddy fabricates a single rubber round for 25 charge", mount.fabricator == kit && mount.fabricate(bot) && bot.cell.charge == before_charge - 25 && pistol.get_ammo(TRUE, FALSE) == before_rounds)
	bot.cell.charge = 0
	COOLDOWN_RESET(bot, tool_cycle)
	COOLDOWN_RESET(mount, ammo_cycle)
	check("an empty bot cell prevents firing or fabrication", !bot.use_module(target) && !mount.fabricate(bot))
	bot.turn_off()
	bot.cell.charge = bot.cell.maxcharge

/datum/ulthor_guardbuddy_probe/proc/test_orders(mob/living/simple_animal/bot/guardbuddy/bot, mob/living/carbon/human/technician, mob/living/carbon/human/ward, obj/machinery/guardbuddy_dock/dock, datum/tgui/dock_ui)
	var/turf/pad = get_turf(dock)
	var/turf/nearby = get_step(pad, SOUTH)
	var/mob/living/carbon/human/officer = new(nearby)
	officer.equipOutfit(/datum/outfit/job/officer)
	var/datum/tgui/security_ui = new(officer, dock, "GuardbuddyDock")
	security_ui.status = UI_INTERACTIVE
	check("standard Security ID can order guard duties and only HoS can order purge", dock.can_order(officer, "secure") && !dock.can_order(officer, "purge") && !dock.can_order(technician, "bodyguard"))
	var/mob/living/carbon/human/commander = new(nearby)
	commander.equipOutfit(/datum/outfit/job/hos)
	check("ordinary HoS ID authorizes purge", dock.can_order(commander, "purge"))
	var/datum/tgui/commander_ui = new(commander, dock, "GuardbuddyDock")
	commander_ui.status = UI_INTERACTIVE
	var/obj/machinery/navbeacon/beacon = locate(/obj/machinery/navbeacon) in bot.beacon_turf("Fore Robotics West")
	check("HoS can designate where purge operates", dock.ui_act("program", list("program" = "purge", "target" = beacon.UID()), commander_ui, commander_ui.state) && bot.guard_area == get_area(beacon))
	qdel(commander_ui)
	qdel(commander)

	check("Security assigns a post to a docked unit", dock.ui_act("program", list("program" = "secure"), security_ui, security_ui.state) && bot.guard_post == nearby)
	dock.ui_act("dispatch", list(), security_ui, security_ui.state)
	officer.forceMove(get_step(nearby, WEST))
	ward.forceMove(get_step(nearby, WEST))
	var/deadline = world.time + 15 SECONDS
	while(bot.on && bot.loc != nearby && world.time < deadline)
		sleep(0.5 SECONDS)
	check("Guardbuddy actually moves to the ordered post", bot.on && bot.loc == nearby)
	dock.ui_act("recall", list(), dock_ui, dock_ui.state)
	check("Guardbuddy leaves its post and returns on recall", wait_for_dock(dock, bot))
	check("Security can assign a beacon's area", dock.ui_act("program", list("program" = "areaguard", "target" = beacon.UID()), security_ui, security_ui.state) && bot.guard_area == get_area(beacon))
	ward.forceMove(get_step(nearby, WEST))
	check("Security assigns an actual crewmember as the bodyguard's ward", dock.ui_act("program", list("program" = "bodyguard", "target" = ward.UID()), security_ui, security_ui.state) && bot.get_escort_target() == ward)
	bot.remove_tool()
	bot.tool_module = new /obj/item/guardbuddy_module/flash(bot)
	COOLDOWN_RESET(bot, tool_cycle)
	dock.ui_act("dispatch", list(), security_ui, security_ui.state)
	var/mob/living/carbon/human/attacker = new(nearby)
	attacker.a_intent = INTENT_HARM
	ward.attack_hand(attacker)
	check("bodyguard identifies the witnessed attacker on its ward", bot.incident_attacker?.resolve() == attacker)
	deadline = world.time + 18 SECONDS
	while(!attacker.handcuffed && world.time < deadline)
		sleep(0.5 SECONDS)
	check("bodyguard uses Flash, restrains the attacker and records the threat", attacker.handcuffed && bot.last_threat == attacker.name && bot.last_threat_time)
	qdel(attacker)
	dock.ui_act("recall", list(), dock_ui, dock_ui.state)
	check("manual recall ends the guard intervention", wait_for_dock(dock, bot) && !bot.incident_attacker && !bot.guarded_person)
	qdel(security_ui)
	qdel(officer)

	// Exercise both temporary access paths with the same running chassis.
	bot.set_assignment("standby", null)
	var/turf/remote_location = locate(163, 175, bot.z)
	check("PDA call temporarily grants the caller's access", bot.pda_call(remote_location, list(ACCESS_MEDICAL), technician) && bot.mode == BOT_SUMMON && (ACCESS_MEDICAL in bot.access_card.access))
	bot.bot_reset()
	check("cancelled PDA call restores exactly the bot's access", !bot.summon_target && !(ACCESS_MEDICAL in bot.access_card.access) && bot.access_card.access == bot.prev_access)
	var/mob/living/silicon/ai/ai = new(locate(162, 177, bot.z), null, null, TRUE)
	var/datum/robot_control/controller = new(ai)
	var/list/robots = controller.ui_data(ai)["robots"]
	var/found = FALSE
	for(var/list/robot_data in robots)
		if(robot_data["ref"] == bot.UID())
			found = robot_data["model"] == bot.bot_type && robot_data["name"] == bot.name
	check("station AI receives Guardbuddy identity in its normal robot list", found)
	check("AI waypoint grants temporary access", bot.call_bot(ai, remote_location, FALSE) && bot.mode == BOT_RESPONDING && (ACCESS_MEDICAL in bot.access_card.access))
	bot.bot_reset()
	check("cancelled AI waypoint restores the bot access card", bot.access_card.access == bot.prev_access)
	qdel(controller)
	sleep(1 SECONDS)
	qdel(ai)
	bot.remote_disabled = TRUE
	check("radio disable blocks remote calls and reports lost dock link", !dock.connected() && !bot.pda_call(remote_location, list(ACCESS_MEDICAL), technician))
	bot.remote_disabled = FALSE
	bot.turn_off()

/datum/ulthor_guardbuddy_probe/proc/test_events(mob/living/simple_animal/bot/guardbuddy/bot, mob/living/carbon/human/technician, mob/living/carbon/human/target, obj/machinery/guardbuddy_dock/dock, datum/tgui/dock_ui, obj/item/circuitboard/guardbuddy_hug_console/hug_board)
	var/turf/pad = get_turf(dock)
	var/turf/nearby = get_step(pad, SOUTH)
	target.forceMove(nearby)
	for(var/program in list("cheer_up", "heckle"))
		dock.ui_act("program", list("program" = program, "target" = target.UID()), dock_ui, dock_ui.state)
		dock.ui_act("dispatch", list(), dock_ui, dock_ui.state)
		COOLDOWN_RESET(bot, social_line)
		bot.chat_assignment()
		check("[program] addresses the assigned crewmember", bot.program == program && !COOLDOWN_FINISHED(bot, social_line))
		bot.turn_off()
	dock.ui_act("program", list("program" = "standby"), dock_ui, dock_ui.state)
	dock.ui_act("dispatch", list(), dock_ui, dock_ui.state)
	dock.ui_act("candy", list(), dock_ui, dock_ui.state)
	var/obj/item/reagent_containers/food/snacks/candy/candy_corn/candy = new(nearby)
	target.put_in_hands(candy)
	bot.attackby(candy, target)
	check("candy event accepts sweets and resumes the selected assignment", QDELETED(candy) && !bot.activity && bot.program == "standby")
	var/obj/item/bedsheet/sheet = new(nearby)
	target.put_in_hands(sheet)
	bot.attackby(sheet, target)
	check("bedsheet starts confusion and stays with the bot", bot.activity == "confusion" && bot.costume == sheet)
	dock.ui_act("recall", list(), dock_ui, dock_ui.state)
	check("recall interrupts confusion and returns the original bedsheet", !bot.activity && !bot.costume && sheet.loc == pad)

	construct_hug_console(technician, hug_board, locate(163, 169, bot.z))
	var/turf/terminal_floor = locate(167, 170, bot.z)
	var/obj/machinery/guardbuddy_hug_console/console = locate() in terminal_floor
	var/datum/component/atom_mounted/mount = console?.GetComponent(/datum/component/atom_mounted)
	check("the public Hug Token terminal is mounted to the R&D wall", mount?.hanging_support_atom == get_step(terminal_floor, NORTHEAST))
	if(check("the wall terminal has station power and a lit display", console?.is_operational() && findtext(overlays2text(console.overlays), "-req_comp0-")))
		var/area/public_hallway = get_area(terminal_floor)
		var/equipment_power = public_hallway.power_equip
		public_hallway.power_equip = FALSE
		console.power_change()
		check("the wall terminal screen goes dark when power is lost", !console.is_operational() && !findtext(overlays2text(console.overlays), "-req_comp0-"))
		public_hallway.power_equip = equipment_power
		console.power_change()
		bot.forceMove(locate(166, 169, bot.z))
		target.forceMove(get_step(terminal_floor, SOUTH))
		check("an assistant can reach the wall terminal from the public corridor", console.Adjacent(target) && get_area(target) == public_hallway)
		bot.turn_on()
		var/obj/item/guardbuddy_hug_token/token = new(terminal_floor)
		target.put_in_hands(token)
		console.attackby(token, target)
		check("the console redeems the token and pages the available bot", QDELETED(token) && bot.activity == "hug")
		bot.process_activity()
		check("bot delivers the hug and returns to its assignment", !bot.activity && bot.stop_reason == "Hug delivered.")

	bot.turn_off()
	bot.forceMove(pad)
	target.forceMove(nearby)
	bot.set_assignment("tourguide", null)
	bot.cell.charge = bot.cell.maxcharge
	bot.dispatch()
	var/deadline = world.time + 185 SECONDS
	while(bot.on && bot.tour_index <= length(bot.tour_beacons) && world.time < deadline)
		sleep(1 SECONDS)
	check("guide reaches all three Ulthor tour stops", bot.tour_index > length(bot.tour_beacons))
	if(bot.tour_index <= length(bot.tour_beacons))
		log_world("Guardbuddy tour stopped at [COORD(bot)], before stop [bot.tour_index]: [bot.stop_reason]")
	bot.turn_off()
	bot.set_assignment("patrol", null)
	var/turf/meeting_point = bot.beacon_turf("U7")
	var/turf/alternate = get_step(meeting_point, EAST)
	var/obj/structure/table/bar_blocker = new(meeting_point)
	var/obj/structure/table/alternate_blocker = new(alternate)
	bot.turn_on()
	check("break event declines when both bar meeting points are occupied", !bot.invite_to_break() && bot.stop_reason == "No free meeting point in the bar.")
	qdel(bar_blocker)
	qdel(alternate_blocker)
	bot.forceMove(meeting_point)
	var/mob/living/simple_animal/bot/guardbuddy/colleague = new(get_step(meeting_point, WEST))
	check("break event can find an open bar meeting point", bot.invite_to_break())
	bot.process_activity()
	check("rumpus holds the bot at the bar with a colleague", bot.activity_at_stop)
	bot.activity_deadline = world.time
	bot.process_activity()
	check("rumpus resumes the existing patrol after the break", !bot.activity && bot.program == "patrol" && bot.stop_reason == "Break finished.")
	qdel(colleague)
	bot.turn_off()

/datum/ulthor_guardbuddy_probe/proc/construct_hug_console(mob/living/carbon/human/technician, obj/item/circuitboard/guardbuddy_hug_console/board, turf/terminal_floor)
	var/turf/original_location = get_turf(technician)
	technician.forceMove(get_step(terminal_floor, NORTH))
	var/obj/machinery/constructable_frame/machine_frame/frame = new(terminal_floor)
	var/obj/item/stack/cable_coil/cables = new(terminal_floor, 5)
	var/obj/item/stock_parts/capacitor/capacitor = new(terminal_floor)
	var/obj/item/screwdriver/screwdriver = new(terminal_floor)
	technician.put_in_hands(cables)
	frame.attackby(cables, technician)
	technician.put_in_hands(board)
	frame.attackby(board, technician)
	technician.put_in_hands(capacitor)
	frame.attackby(capacitor, technician)
	technician.put_in_hands(screwdriver)
	frame.screwdriver_act(technician, screwdriver)
	technician.drop_item_ground(screwdriver)
	technician.forceMove(original_location)
	var/obj/machinery/guardbuddy_hug_console/console = locate() in terminal_floor
	check("a normal machine frame constructs a Hug Token console from the printed board", console && (board in console.component_parts))
	return console

/datum/ulthor_guardbuddy_probe/proc/test_dock_failures(mob/living/simple_animal/bot/guardbuddy/bot, obj/machinery/guardbuddy_dock/dock)
	var/turf/pad = get_turf(dock)
	bot.forceMove(get_step(pad, SOUTH))
	bot.cell.charge = bot.cell.maxcharge
	var/mob/living/simple_animal/bot/guardbuddy/second_bot = new(pad)
	bot.recall("Test occupied pad.")
	var/deadline = world.time + 20 SECONDS
	while(bot.on && world.time < deadline)
		sleep(0.5 SECONDS)
	check("return stops after bounded retries with a second bot on the pad", !bot.on && bot.stop_reason == "The charging pad is occupied.")
	qdel(second_bot)
	dock.stat |= NOPOWER
	check("unpowered dock rejects self-return from the corridor", !bot.recall("Test power outage."))
	dock.stat &= ~NOPOWER
	bot.set_assignment("patrol", null)
	bot.turn_on()
	var/obj/machinery/navbeacon/beacon = locate(/obj/machinery/navbeacon) in bot.beacon_turf("Fore Robotics West")
	bot.current_beacon = beacon
	var/list/patrol_registry = GLOB.navbeacons["[bot.z]"]
	patrol_registry -= beacon
	bot.patrol_beacons()
	patrol_registry += beacon
	check("disappearing patrol beacon stops the bot with a clear reason", !bot.on && bot.stop_reason == "The patrol beacon is missing.")
