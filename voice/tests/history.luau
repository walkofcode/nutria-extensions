local W = require("./_world")
local sample = '{"version":4,"status":"ok","text":"private words"}'
return {
	["only the private detail remembers the chat title at delivery"] = function(t)
		local w = W.new(t)
		w.receive("a",0,"Sample discussion")
		w.restart()
		w.finish("finished",sample)
		t.equal(w.read("a").chat_title,"Sample discussion")
		local scope = {kind="project",project="sample"}
		local detail = w.run("browse",{scope=scope,args={id="a"}})
		t.contains(t.json(detail.tree),"Sample discussion")
		t.ok(not string.find(t.json(w.run("render",{scope=scope})),"Sample discussion",1,true))
	end,
	["only the window sees the search, detail, audio and confirmations"] = function(t)
		local w = W.new(t)
		w.receive("a")
		w.finish("finished",sample)
		local scope = {kind="project",project="sample"}
		local door = w.run("render",{scope=scope})
		t.equal(door.children[1].title.es,"Abrir el historial")
		local page = w.run("browse",{scope=scope,values={text="WORDS"}})
		t.contains(t.json(page.tree),"private words")
		t.equal(w.run("render",{scope=scope,window=page.window}),page.tree)
		local detail = w.run("browse",{scope=scope,args={id="a"}})
		t.contains(t.json(detail.tree),"composer.insert")
		t.contains(t.json(detail.tree),"audio")
		t.contains(t.json(detail.tree),"confirm")
		t.equal(w.run("render",{scope=scope}),door)
		t.fails(w.run,"tool_delete",{args={project="sample",what="project",confirm=false}})
		w.run("tool_delete",{args={project="sample",id="a",what="audio",confirm=true}})
		t.equal(w.read("a").text,"private words")
		t.equal(w.deleted.filea,true)
		w.run("tool_delete",{args={project="sample",what="project",confirm=true}})
		t.fails(w.read,"a")
	end,
	["retention ends at the chosen day and never removes text"] = function(t)
		for _, days in {0,7,30,90} do
			local w = W.new(t,{days=tostring(days)})
			for _, age in {1,7,29,30,90,365} do
				w.receive(tostring(age),age)
				w.finish("finished",sample)
			end
			w.restart()
			w.run("expire",{late=40})
			for _, age in {1,7,29,30,90,365} do
				t.equal(w.deleted["file"..age] == true,days > 0 and age >= days)
				t.equal(w.read(tostring(age)).text,"private words")
			end
		end
	end,
	["search a year in pages and offer to free the oldest month"] = function(t)
		local storage = {usage={}}
		local text = string.rep("example ",3600)
		for month=1,12 do
			local key = string.format("history:dest:2025-%02d:0001",month)
			local page = {rows={},bytes=0}
			for day=1,30 do
				local row = {id=month.."-"..day, text=text,state="ready",created=1700000000,seconds=1800}
				if day==1 and month==1 then row.text ..= "needle" end
				table.insert(page.rows,row)
				page.bytes += #row.text + 420
			end
			storage[key] = page
			storage.usage[key] = page.bytes
		end
		local bytes = #t.json(storage)
		t.ok(bytes > 10000000 and bytes < 16*1024*1024)
		local w = W.new(t,nil,storage)
		local a = {project="sample",text="needle"}
		for i=1,6 do
			local page = w.run("tool_search",{args=a})
			a.after = page.after
			if i < 6 then t.ok(a.after) else t.equal(page.items[1].id,"1-1") end
		end
		storage.usage.other = 4000000
		w = W.new(t,nil,storage)
		t.ok(w.run("tool_list",{args={project="sample"}}).storage_warning)
		w.run("tool_delete",{args={project="sample",what="oldest",confirm=true}})
		t.equal(w.storage()["history:dest:2025-01:0001"],nil)
	end,
}
