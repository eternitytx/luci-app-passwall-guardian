-- Keep site-specific routes on the router. Only the opt-in profile uses them.
return function(profile, overlay)
 local function splitBypass(name, value)
  local items={}
  for item in value:gmatch('[^,%s]+') do
   items[#items+1]=overlay.replace[item] or item
  end
  return name..' = '..table.concat(items,', ')
 end
 for _,name in ipairs({'skip%-proxy','tun%-excluded%-routes'}) do
  profile=profile:gsub('('..name..')[ \t]*=[ \t]*([^\n]+)',splitBypass)
 end
 local header='[Rule]\n'..table.concat(overlay.rules,'\n')..'\n'
 local body,count=profile:gsub('%[Rule%]\n',function() return header end,1)
 assert(count==1)
 return '# EternityX-Tailscale\n'..body
end
