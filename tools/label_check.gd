@tool
extends SceneTree

## Proof that labels come from named data rather than invented text: builds the label
## table from CityData and reports what it found. Fails if the table is empty or holds
## unnamed entries, which is what would happen if the map stopped carrying names.


func _initialize() -> void:
	var city := CityData.load_city()
	var w := CityWorld.new()
	root.add_child(w)
	w.setup(city)
	var pl: CityPlayer = CityPlayer.new()
	root.add_child(pl)
	var hud := load("res://scripts/hud.gd")
	var labels = hud.PlaceLabels.new()
	root.add_child(labels)
	labels.setup(city, w, pl)
	var kinds := {}
	var bad := 0
	for it in labels.items:
		kinds[it["k"]] = int(kinds.get(it["k"], 0)) + 1
		if String(it["n"]) == "":
			bad += 1
		if not (it["p"] as Vector3).is_finite():
			bad += 1
	print("LABEL CHECK %d labels: %s" % [labels.items.size(), kinds])
	var shown: Array[String] = []
	for i in range(mini(10, labels.items.size())):
		shown.append("%s(%s)" % [labels.items[i]["n"], labels.items[i]["k"]])
	print("   sample: " + ", ".join(shown))
	var fails := 0
	if labels.items.size() < 40:
		print("   FAIL only %d labels - the map has stopped carrying place names" % labels.items.size())
		fails += 1
	if bad > 0:
		print("   FAIL %d labels are unnamed or off-world" % bad)
		fails += 1
	var named_roads := 0
	for r in city.roads:
		if String(r["name"]) != "":
			named_roads += 1
	print("   named roads in the data: %d of %d" % [named_roads, city.roads.size()])
	if named_roads == 0:
		print("   FAIL no road carries a name")
		fails += 1
	print("LABEL CHECK %s (%d failures)" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)
