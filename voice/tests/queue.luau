local W = require("./_world")
return {
	["queued captures appear immediately and deleting a project also cancels the line"] = function(t)
		local w = W.new(t)
		w.receive("z")
		w.receive("a")
		t.equal(w.read("a").state,"waiting")
		w.run("tool_delete",{args={project="sample",what="project",confirm=true}})
		w.finish("finished",'{"status":"ok","text":"late"}')
		t.equal(#w.starts,1)
		t.equal(#w.failures,2)
		t.equal(w.deleted.filea,true)
	end,
	["a recording with no speech ends at once as nothing heard, and another error is tried again"] = function(t)
		local w = W.new(t)
		w.receive("a")
		w.finish("finished",'{"status":"error","message":"no speech was heard in the file; nothing to print"}',4)
		t.equal(#w.starts,1)
		t.equal(w.texts[1],{id="a",text=""})
		t.equal(#w.failures,0)
		t.equal(w.read("a").state,"empty")
		w.receive("b")
		w.finish("finished",'{"status":"error","message":"sample"}',1)
		t.equal(#w.starts,3)
		t.equal(#w.texts,1)
	end,
	["restart while busy, after delivery and after a result preserves order"] = function(t)
		local w = W.new(t,{language="es",model="sample"})
		w.busy = true
		w.receive("a")
		w.restart()
		w.receive("a")
		w.receive("b")
		t.equal(#w.starts,0)
		w.busy = false
		w.run("resume",{})
		t.equal(w.starts[1].call,4)
		t.equal(w.starts[1].words,{"sample","es"})
		w.restart()
		w.run("resume",{})
		t.equal(#w.starts,1)
		local a = w.finish("finished",'{"version":6,"status":"ok","text":"sample"}')
		t.equal(w.texts[1],{id="a",text="sample"})
		w.restart()
		w.run("finished",a)
		t.equal(w.starts[2].file,"fileb")
		w.finish("finished",'{"version":4,"status":"ok","text":" "}')
		t.equal(w.texts[2],{id="b",text=""})
		t.equal(w.read("b").state,"empty")
		w.restart()
		w.receive("a")
		t.equal(#w.starts,2)
		t.equal(#w.texts,2)
	end,
	["a failed program stops at three attempts and keeps the audio"] = function(t)
		for _, state in {"missing","too_long","interrupted","unsupported","failed"} do
			local w = W.new(t)
			w.receive("a",100)
			for _=1,3 do
				w.restart()
				if state == "unsupported" then w.finish("finished",'{"version":5}')
				elseif state == "failed" then w.finish("finished",'{"status":"error","message":"private"}')
				else w.finish(state) end
			end
			t.equal(#w.starts,3)
			t.equal(w.read("a").state,state)
			t.equal(#w.failures,1)
			t.equal(w.failures[1].retry,true)
			if state == "missing" then
				w.run("tool_delete",{args={project="sample",id="a",what="recording",confirm=true}})
				t.equal(w.failures[2].retry,false)
				continue
			end
			w.run("expire",{})
			t.equal(w.deleted.filea,nil)
			w.run("tool_transcribe",{args={project="sample",id="a"}})
			t.equal(#w.starts,4)
		end
	end,
}
