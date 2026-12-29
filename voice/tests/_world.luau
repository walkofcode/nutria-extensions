local W = {}
function W.new(t, settings, storage)
	local w = {starts={}, texts={}, failures={}, deleted={}}
	local answers = {
		projects = function() return {{project="sample",enabled=true,id="dest"}} end,
		["programs.start"] = function(a)
			if w.invalid then error("invalid arguments") end
			if w.busy then return "busy" end
			w.busy = true
			table.insert(w.starts,a)
			return "started"
		end,
		["captures.say"] = function() end,
		["captures.text"] = function(a) if w.stop then error("stopped") end table.insert(w.texts,a) end,
		["captures.fail"] = function(a) table.insert(w.failures,a) end,
		["files.list"] = function() return w.files or {} end,
		["files.info"] = function() return {} end,
		["files.delete"] = function(a) w.deleted[a.id] = true end,
	}
	local ext
	function w.restart()
		ext = t.start({settings=settings,storage=if ext then ext.storage() else storage,answers=answers})
		w.run = ext.run
		w.storage = ext.storage
	end
	w.restart()
	local door = w.run("render",{})
	local function check()
		t.equal(w.run("render",{}),door)
		t.equal(ext.published("voice/history"),nil)
	end
	function w.receive(id,days,title)
		t.equal(w.run("receive",{id=id,chat_title=title,file="file"..id,destination="dest",seconds=32,
			created=os.time()-(days or 0)*86400}),id)
		check()
	end
	function w.finish(ended,stdout,code)
		local a = {tag=w.starts[#w.starts].tag,ended=ended,stdout=stdout or "",code=code or 0,stderr="private error"}
		w.busy = false
		w.run("finished",a)
		check()
		return a
	end
	function w.read(id)
		return w.run("tool_read",{args={id=id,project="sample"}})
	end
	return w
end
return W
