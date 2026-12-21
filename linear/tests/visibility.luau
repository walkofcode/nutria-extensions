local world = require("./_world")
return {
	["showing speeds up sync and hiding restores a minute including unknown visibility"] = function(t)
		local linear = world.linear({ world.issue(1) })
		local ext = world.start(t, linear)
		ext.run("sync_now", {})
		for _, visible in { false, true, false, "unknown" } do
			local before = linear.count("Issues")
			for _ = 1, 4 do
				ext.run("sync", { job = "sync", visible = if visible == "unknown" then nil else visible })
			end
			t.equal(linear.count("Issues") - before, if visible == true then 4 else 1)
		end
		t.equal(ext.storage().teams_ticks, 4)
	end,
}
