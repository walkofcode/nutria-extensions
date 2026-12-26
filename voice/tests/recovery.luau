local W = require("./_world")

return {
	["restart after removing the queue entry discards a stranded copy of the result"] = function(t)
		local key = "end:wait:000000000001:a:1:0"
		local w = W.new(t,nil,{[key]={state="ready",text="private"}})
		w.run("resume",{})
		t.equal(w.storage()[key],nil)
	end,
	["a recording newer than the restored backup is in the history, and is transcribed when asked"] = function(t)
		local w = W.new(t)
		w.files = {
			{id="a",recording="a",destination="dest",seconds=7,created=os.time(),held=true,taken=false},
			{id="b",recording="b",destination="dest",seconds=7,created=os.time(),held=false,taken=false},
		}
		w.run("resume",{})
		w.run("resume",{})
		local listed = w.run("tool_list",{args={project="sample"}}).items
		t.equal(#listed,1)
		t.equal(listed[1].state,"held")
		t.equal(#w.starts,0)
		w.run("tool_transcribe",{args={project="sample",id="a"}})
		t.equal(w.starts[1].file,"a")
		w.finish("finished",'{"status":"ok","text":"found"}')
		w.run("resume",{})
		t.equal(w.read("a").text,"found")
		t.equal(#w.starts,1)
	end,
	["a held recording can be deleted without transcribing it"] = function(t)
		local w = W.new(t)
		w.files = {{id="a",recording="a",destination="dest",seconds=7,created=os.time(),held=true}}
		w.run("resume",{})
		w.run("tool_delete",{args={project="sample",id="a",what="recording",confirm=true}})
		t.ok(w.deleted.a)
		w.files = {}
		w.run("resume",{})
		t.equal(#w.run("tool_list",{args={project="sample"}}).items,0)
	end,
	["a full month rolls over before a pending transcript exceeds the host limit"] = function(t)
		local month = "history:dest:" .. os.date("!%Y-%m") .. ":0001"
		local rows = {}
		for i=1,31 do
			table.insert(rows,{id="old"..i,text=string.rep("a",29900),state="ready",created=os.time()})
		end
		local w = W.new(t,nil,{[month]={rows=rows,bytes=939000}})
		w.receive("a")
		w.finish("finished",'{"status":"ok","text":"'..string.rep("b",130000)..'"}')
		t.equal(w.read("a").state,"ready")
		t.equal(#w.texts,1)
	end,
	["a process stop before the device reply replays the saved result"] = function(t)
		local w = W.new(t)
		w.receive("a")
		w.stop = true
		w.finish("finished",'{"version":4,"status":"ok","text":"sample"}')
		t.equal(#w.texts,0)
		w.restart()
		w.stop = false
		w.run("resume",{})
		t.equal(w.texts[1].text,"sample")
		t.equal(#w.starts,1)
	end,
	["bad settings or an unreadable reply do not stop the next recording"] = function(t)
		local w = W.new(t)
		w.invalid = true
		w.receive("a")
		t.equal(w.read("a").state,"settings")
		w.invalid = false
		w.receive("b")
		w.finish("finished","not json")
		w.finish("finished",'{"status":"ok","text":"done"}')
		t.equal(w.read("b").state,"ready")
	end,
}
