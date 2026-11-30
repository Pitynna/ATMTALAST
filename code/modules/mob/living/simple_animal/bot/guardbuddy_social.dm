/obj/item/guardbuddy_chassis/guide
	name = "Robuddy guide chassis"
	desc = "A PR-4 shell with slots for the same service parts used by a Guardbuddy."
	icon = 'icons/obj/guardbuddy/pr-4.dmi'
	unit_name = "Robuddy"

/obj/item/guardbuddy_hug_token
	name = "Hug Token"
	desc = "A voucher for a robotic hug. Insert it into a Guardbuddy hug console."
	icon = 'icons/obj/economy.dmi'
	icon_state = "coin_gold_heads"
	item_state = "coin"
	w_class = WEIGHT_CLASS_TINY

/obj/item/circuitboard/guardbuddy_hug_console
	board_name = "Guardbuddy Hug Console"
	build_path = /obj/machinery/guardbuddy_hug_console
	board_type = "machine"
	greyscale_colors = CIRCUIT_COLOR_SCIENCE
	req_components = list(/obj/item/stock_parts/capacitor = 1)

/obj/machinery/guardbuddy_hug_console
	name = "Guardbuddy hug console"
	desc = "A public terminal that pages an available Guardbuddy when a Hug Token is inserted."
	icon = 'icons/obj/machines/terminals.dmi'
	icon_state = "req_comp_off"
	density = FALSE
	anchored = TRUE
	idle_power_usage = 5

/obj/machinery/guardbuddy_hug_console/Initialize(mapload)
	. = ..()
	component_parts = list(new /obj/item/circuitboard/guardbuddy_hug_console(null), new /obj/item/stock_parts/capacitor(null))
	if(mapload && (pixel_x || pixel_y) && find_and_mount_on_atom())
		layer = WALL_OBJ_LAYER
	update_icon(UPDATE_OVERLAYS)

/obj/machinery/guardbuddy_hug_console/power_change(forced = FALSE)
	. = ..()
	if(.)
		update_icon(UPDATE_OVERLAYS)

/obj/machinery/guardbuddy_hug_console/update_overlays()
	. = ..()
	if(is_operational() && !panel_open)
		. += "req_comp0"
		. += emissive_appearance(icon, "req_comp0", src, alpha = alpha)

/obj/machinery/guardbuddy_hug_console/screwdriver_act(mob/living/user, obj/item/tool)
	. = default_deconstruction_screwdriver(user, "req_comp_open", "req_comp_off", tool)
	if(.)
		update_icon(UPDATE_OVERLAYS)

/obj/machinery/guardbuddy_hug_console/crowbar_act(mob/living/user, obj/item/tool)
	return default_deconstruction_crowbar(user, tool)

/obj/machinery/guardbuddy_hug_console/attackby(obj/item/item, mob/user, params)
	if(!istype(item, /obj/item/guardbuddy_hug_token) || user.a_intent == INTENT_HARM)
		return ..()
	if(!is_operational() || !ishuman(user) || user.incapacitated() || !Adjacent(user))
		return ATTACK_CHAIN_BLOCKED_ALL
	var/mob/living/simple_animal/bot/guardbuddy/closest
	var/closest_distance = 33
	for(var/mob/living/simple_animal/bot/guardbuddy/bot in GLOB.bots_list)
		if(bot.z != z || bot.remote_disabled || !bot.can_start_activity() || bot.is_security_assignment())
			continue
		var/distance = get_dist(src, bot)
		if(distance >= closest_distance)
			continue
		closest = bot
		closest_distance = distance
	if(!closest || !user.drop_transfer_item_to_loc(item, src))
		to_chat(user, span_warning("No Guardbuddy is available for a hug."))
		return ATTACK_CHAIN_BLOCKED_ALL
	if(!closest.start_activity("hug", user))
		user.put_in_hands(item)
		return ATTACK_CHAIN_BLOCKED_ALL
	qdel(item)
	to_chat(user, span_notice("[closest] is on its way."))
	return ATTACK_CHAIN_BLOCKED_ALL

/mob/living/simple_animal/bot/guardbuddy
	var/activity
	var/activity_deadline = 0
	var/datum/weakref/activity_target
	var/turf/activity_stop
	var/activity_at_stop = FALSE
	var/obj/item/bedsheet/costume
	var/tour_index = 1
	var/tour_next_stop_at = 0
	var/static/list/tour_beacons = list("Fore Robotics West", "Fore Robotics East", "U7")
	var/static/list/tour_lines = list(
		"Welcome to Ulthor. This is the Robotics reception. The engineers in there can print you a companion like me.",
		"Through the doors is the Science break room, with Research and Development beside it.",
		"This is the bar. You can meet the crew between shifts here. Thanks for coming along!",
	)
	COOLDOWN_DECLARE(social_line)
	COOLDOWN_DECLARE(break_check)

/mob/living/simple_animal/bot/guardbuddy/proc/is_follow_assignment()
	return program in list("escort", "bodyguard", "cheer_up", "heckle")

/mob/living/simple_animal/bot/guardbuddy/proc/chat_assignment()
	var/mob/living/carbon/human/target = get_escort_target()
	escort()
	if(!on || !target || !Adjacent(target) || !COOLDOWN_FINISHED(src, social_line))
		return
	COOLDOWN_START(src, social_line, 20 SECONDS)
	if(program == "cheer_up")
		speak("[target], I heard the station has great atmosphere. Engineering insists it is because of them.")
	else
		speak("[target], your tabs have tabs. I checked.")
	update_icon()

/mob/living/simple_animal/bot/guardbuddy/proc/beacon_turf(tag)
	for(var/obj/machinery/navbeacon/beacon in GLOB.navbeacons["[z]"])
		if(beacon.location == tag)
			return get_turf(beacon)
	return null

/mob/living/simple_animal/bot/guardbuddy/proc/guide_tour()
	if(tour_index > length(tour_beacons))
		if(!recall("Ulthor tour completed."))
			stop_mission("Ulthor tour completed.")
		return
	if(world.time < tour_next_stop_at)
		return
	var/turf/stop = beacon_turf(tour_beacons[tour_index])
	if(!stop)
		stop_mission("The next tour stop is unavailable.")
		return
	mode = BOT_MOVING
	if(loc == stop)
		speak(tour_lines[tour_index])
		tour_index++
		tour_next_stop_at = world.time + 8 SECONDS
		set_path(null)
		return
	navigate_to(stop, "Could not reach the next tour stop.")

/mob/living/simple_animal/bot/guardbuddy/proc/can_start_activity()
	return on && !activity && isturf(loc) && mode != BOT_GO_HOME && mode != BOT_RESPONDING && mode != BOT_SUMMON && mode != BOT_HUNT && mode != BOT_ARREST

/mob/living/simple_animal/bot/guardbuddy/proc/activity_label()
	switch(activity)
		if("rumpus")
			return activity_at_stop ? "On break at the bar" : "Heading to the bar"
		if("candy")
			return "Looking for candy"
		if("hug")
			return "Delivering a hug"
		if("confusion")
			return "Confused by bedsheet"
	return null

/mob/living/simple_animal/bot/guardbuddy/proc/start_activity(new_activity, mob/living/carbon/human/target)
	if(!can_start_activity())
		return FALSE
	bot_reset()
	activity = new_activity
	activity_target = target ? WEAKREF(target) : null
	activity_deadline = world.time + (new_activity == "rumpus" ? 180 SECONDS : 120 SECONDS)
	update_icon()
	return TRUE

/mob/living/simple_animal/bot/guardbuddy/proc/invite_to_break()
	if(!can_start_activity())
		return FALSE
	var/turf/meeting_point = beacon_turf("U7")
	var/turf/bar_stop = meeting_point
	var/list/ignore_bot = list(src)
	if(meeting_point && meeting_point.is_blocked_turf(ignore_atoms = ignore_bot))
		bar_stop = get_step(meeting_point, EAST)
	if(!bar_stop || get_area(bar_stop) != get_area(meeting_point) || bar_stop.is_blocked_turf(ignore_atoms = ignore_bot))
		stop_reason = "No free meeting point in the bar."
		return FALSE
	if(!start_activity("rumpus"))
		return FALSE
	activity_stop = bar_stop
	speak("Taking a break at the bar. I will resume my assignment afterward.")
	return TRUE

/mob/living/simple_animal/bot/guardbuddy/proc/clear_activity()
	if(!activity)
		return
	activity = null
	activity_target = null
	activity_stop = null
	activity_at_stop = FALSE
	activity_deadline = 0
	if(costume)
		costume.forceMove(get_turf(src))
		costume = null
	if(!QDELETED(src))
		update_icon()

/mob/living/simple_animal/bot/guardbuddy/proc/end_activity(reason)
	bot_reset()
	stop_reason = reason

/mob/living/simple_animal/bot/guardbuddy/proc/process_activity()
	if(world.time >= activity_deadline)
		end_activity(activity_at_stop ? "Break finished." : "Interlude finished.")
		return
	switch(activity)
		if("rumpus")
			if(!activity_stop)
				end_activity("Bar meeting point unavailable.")
			else if(loc != activity_stop)
				mode = BOT_MOVING
				navigate_to(activity_stop, "Could not reach the bar.")
			else if(!activity_at_stop)
				activity_at_stop = TRUE
				activity_deadline = world.time + 30 SECONDS
				set_path(null)
				for(var/mob/living/simple_animal/bot/guardbuddy/colleague in view(5, src))
					if(colleague != src && get_area(colleague) == get_area(src))
						speak("Hello, [colleague]. How is the shift treating you?")
						return
				speak("I have reserved this patch of floor for my break.")
		if("candy")
			if(COOLDOWN_FINISHED(src, social_line))
				COOLDOWN_START(src, social_line, 15 SECONDS)
				speak("Does anyone have a piece of candy for a hardworking robot?")
		if("hug")
			var/mob/living/carbon/human/recipient = activity_target?.resolve()
			if(!recipient || recipient.z != z || recipient.stat == DEAD)
				end_activity("Hug recipient unavailable.")
			else if(Adjacent(recipient))
				recipient.visible_message(span_notice("[src] gives [recipient] a friendly robotic hug."))
				speak("One hug, delivered.")
				end_activity("Hug delivered.")
			else
				mode = BOT_MOVING
				navigate_to(get_turf(recipient), "Could not reach the hug recipient.", 1)

/mob/living/simple_animal/bot/guardbuddy/proc/handle_social_item(obj/item/item, mob/user)
	if(user.a_intent == INTENT_HARM || !on)
		return FALSE
	if(activity == "candy" && istype(item, /obj/item/reagent_containers/food/snacks/candy))
		if(!user.drop_transfer_item_to_loc(item, src))
			return TRUE
		qdel(item)
		speak("Thank you, [user]! My warranty now includes one piece of candy.")
		end_activity("Candy received.")
		return TRUE
	if(istype(item, /obj/item/bedsheet) && can_start_activity() && user.drop_transfer_item_to_loc(item, src))
		start_activity("confusion")
		costume = item
		activity_deadline = world.time + 8 SECONDS
		speak("My camera is reporting one hundred percent linen.")
		update_icon()
		return TRUE
	return FALSE
