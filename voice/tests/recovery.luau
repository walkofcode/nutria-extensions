local W = require("./_world")

return {
	["restart after removing the queue entry discards a stranded copy of the result"] = function(t)
		local key = "end:wait:000000000001:a:1:0"
		local w = W.new(t,nil,{[key]={state="ready",text="private"}})
		w.run("resume",{})
		t.equal(w.storage()[key],nil)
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
