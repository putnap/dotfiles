def merge_owned($wanted; $previous; $protected):
  reduce (($previous // {}) | keys[]) as $key (. ;
    if ($wanted | has($key) | not) and has($key) and .[$key] == $previous[$key]
    then del(.[$key]) else . end) |
  reduce ($wanted | keys[]) as $key (. ;
    if ($protected | index($key)) != null then error("protected setting: " + $key)
    elif ($wanted[$key] | type) == "object" then
      .[$key] = ((.[$key] // {}) | merge_owned($wanted[$key]; $previous[$key]; $protected))
    else .[$key] = $wanted[$key] end);
($live[0] | merge_owned($wanted[0]; $previous[0][$name]; $protected)) as $merged |
if any($protected[]; . as $key | $merged[$key] != $live[0][$key]) then error("protected field changed")
else $merged end
