extends Node2D
const ART = {"settings":preload("res://menu/trim_settings.svg"),"about":preload("res://menu/trim_about.svg"),"quit":preload("res://menu/trim_quit.svg")}
var page := ""
var time := 0.0

func _ready() -> void:
	get_parent().resized.connect(queue_redraw)

func _process(delta:float) -> void:
	if is_visible_in_tree():
		time += delta
		queue_redraw()

func _draw() -> void:
	if not ART.has(page): return
	draw_set_transform(Vector2(0,-17),0,Vector2(get_parent().size.x/624.0,1))
	draw_texture_rect(ART[page],Rect2(0,0,624,119),false)
	for i in 20:
		var u := (float(i%5)+.5)/5
		var p := Vector2((i+.5)*31.2,18+64*u*(1-u))
		var intensity := .55+.45*sin(time*3.3-i*1.8)
		var color := Color("#ffbe51")
		if i%2 == 1:
			color = Color("#ff6056") if page=="settings" else (Color("#78dfff") if page=="quit" else Color("#ffeeb9"))
		for ring in range(6,0,-1):
			draw_circle(p,3+ring*1.65,Color(color,.095*intensity))
		draw_circle(p,3.25,color.darkened(.25*(1-intensity)),true,-1,true)
		draw_circle(p,1.2+intensity,Color.WHITE,true,-1,true)

