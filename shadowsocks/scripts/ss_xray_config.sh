#!/bin/sh

# Read decoded JSON from stdin. These tags were reserved by the removed local
# aggregate generator. Ordinary blackhole outbounds and other xagg_* tags remain
# valid; this check does not remove or rewrite the user's saved JSON.
# The firmware jq has no regex library, so check the numbered suffix as ASCII.
ss_xray_is_retired_aggregate(){
	jq -e '
		((.outbounds? | if type == "array" then . else [] end)
		 + (.outbound? | if type == "object" then [.] else [] end))
		| any(.[];
			(.tag? | if type == "string"
			 then (. == "xagg_meta" or
				(startswith("xagg_") and
				 (.[5:] | length > 0 and
				  (explode | all(.[]; . >= 48 and . <= 57)))))
			 else false end))
	' >/dev/null 2>&1
}
