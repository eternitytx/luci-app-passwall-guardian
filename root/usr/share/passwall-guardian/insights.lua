-- Build insights from the same snapshot as the node pool.
return function(R,st,snap)
  local history, samples = st.history or {}, st.samples or {}
  local mainSamples=st.node==snap.active and st.mainSamples or {}
  local now = os.time()
  local dayStart = os.date("*t", now)
  dayStart.hour, dayStart.min, dayStart.sec = 0, 0, 0
  dayStart = os.time(dayStart)
  local active = snap.active
  local nodes, providers, provMap = {}, {}, {}
  local bestName, bestAvg, bestN = nil, -1, 0

  local function todayStats(id)
    local sum, n = 0, 0
    for _, h in ipairs(history[id] or {}) do
      if type(h) == "table" and tonumber(h[1]) and tonumber(h[1]) >= dayStart then
        sum, n = sum + (tonumber(h[2]) or 0), n + 1
      end
    end
    return sum, n
  end

  for _, node in ipairs(snap.nodes or {}) do
    local id = node.id
    local hist = history[id] or {}
    local streak,fails=0,0
    local a=id==active and mainSamples or samples[id] or {}
    for i=#a,1,-1 do if a[i]>=0 then streak=streak+1 else break end end
    for i=#a,1,-1 do if a[i]<0 then fails=fails+1 else break end end
    local nodeHistory = {}
    for i, h in ipairs(hist) do nodeHistory[i] = { h[1], h[2], h[3] } end
    nodes[#nodes + 1] = {
      id = id, name = node.name, provider = node.provider, score = node.score,
      n = node.n, good = node.good, ms = node.ms, excluded = node.excluded,
      paid = node.paid, supported = node.supported, history = nodeHistory,
      streak = streak, unstable = (id ~= active and fails >= 3) and true or false,
    }
    local pname = node.provider or ""
    local p = provMap[pname]
    if not p then
      p = { name = pname, good = 0, n = 0, rate = 0 }
      provMap[pname] = p
      providers[#providers + 1] = p
    end
    p.good = p.good + (tonumber(node.good) or 0)
    p.n = p.n + (tonumber(node.n) or 0)
    local s, cnt = todayStats(id)
    if cnt >= 3 and fails<3 and not node.excluded and node.supported and (node.good or 0)>0 then
      local a = s / cnt
      if a > bestAvg then bestAvg, bestName, bestN = a, node.name or tostring(id), cnt end
    end
  end

  for _, p in ipairs(providers) do p.rate = p.n > 0 and p.good / p.n or 0 end
  table.sort(providers, function(a, b)
    if a.rate ~= b.rate then return a.rate > b.rate end
    return tostring(a.name) < tostring(b.name)
  end)
  table.sort(nodes, function(a, b)
    local ae, be = a.excluded and 1 or 0, b.excluded and 1 or 0
    if ae ~= be then return ae < be end
    local as, bs = tonumber(a.score) or -1, tonumber(b.score) or -1
    if as ~= bs then return as > bs end
    if a.id==b.id then return false end
    if a.id == active then return true end
    if b.id == active then return false end
    return tostring(a.id) < tostring(b.id)
  end)

  local best = bestName and { name = bestName, avg = math.floor(bestAvg*10+0.5)/10, n = bestN } or nil
  local sites={}
  -- Sidecar samples are optional. Never expose the raw history file.
  local fs=require'nixio.fs'
  local dir="/tmp/eternity-center"
  local parent,file=fs.lstat(dir),fs.lstat(dir.."/history.json")
  if active and parent and parent.uid==0 and parent.type=="dir" and file and file.type=="reg" and file.uid==0 and file.size<1048576 then
    for _,h in ipairs(R.load(dir.."/history.json",{}) or {}) do
      if type(h)=="table" and h.node==active and type(h.at)=="number" and h.at>=now-86400 and h.at<=now and type(h.checks)=="table" then
        for _,k in ipairs({"chatgpt","claude","gemini","github"}) do
          local check=h.checks[k]
          if type(check)=="table" and type(check.ok)=="boolean" then
            local v=sites[k] or {n=0,good=0}
            v.n=v.n+1
            if check.ok then v.good=v.good+1 end
            sites[k]=v
          end
        end
      end
    end
  end
  return {active=active,nodes=nodes,providers=providers,best=best,sites=sites}
end
