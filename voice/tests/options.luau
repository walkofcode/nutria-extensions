local W = require("./_world")

return {
	["each model and language combination uses its own declared call"] = function(t)
		for index, settings in {{},{model="sample"},{language="en"},{model="sample",language="es"}} do
			local w = W.new(t,settings)
			w.receive("a")
			t.equal(w.starts[1].call,index)
			t.equal(w.starts[1].file,"filea")
			w.finish("finished",'{"status":"ok","text":"private"}')
			local options = w.run("browse",{scope={project="sample"},args={options=true}})
			t.equal(options.tree.children[2].action["do"],"confirm")
			t.equal(w.run("days",{})[4].value,"0")
			t.fails(w.run,"tool_read",{args={project="other",id="a"}})
		end
	end,
	["the line stays ordered after restarts within the same second"] = function(t)
		local w = W.new(t)
		w.busy = true
		for _, id in {"z","y","a"} do
			w.receive(id)
			w.restart()
		end
		w.busy = false
		w.run("resume",{})
		for i, id in {"z","y","a"} do
			t.equal(w.starts[i].file,"file"..id)
			w.finish("finished",'{"status":"ok","text":"sample"}')
		end
	end,
}
