class_name RunLoop
extends RefCounted
## Bucle de partida (carril BO, "inicio solo"): campaña de campamento + arena.
##
## `RunState` guarda el estado; este archivo ejecuta las ACCIONES del bucle:
##
##   sell_loot(run)            -> vende el baúl con los precios de `Economy`
##   shop_offers(run) / buy()  -> tienda del campamento: el puesto propio (venda,
##                                botiquín, arma barata, armadura, comida) MÁS las
##                                listas de vendedor MEDIDAS (`economy.json`) de
##                                las tiendas del pueblo donde se acampa
##   treat(run)                -> usa `Fighter.apply_treatment` (venda/botiquín)
##   prosthetic_offers(run) /
##   install_prosthetic(run)   -> instala una prótesis (origen o baúl) en el
##                                miembro amputado con la API de `Fighter`
##   recruit_offer(run) /
##   recruit(run, offer)       -> NPC neutral del tema, precio con `Economy`
##   battle_setup(run)         -> qué equipo/condición llevar a la arena y la
##                                calidad del set enemigo según el día
##   finish_battle(run, res)   -> traslada el botín al baúl, cuenta la pelea,
##                                aplica heridas persistentes, sube el día,
##                                descansa la noche o cierra la partida si P1
##                                murió
##   rest(run, days)           -> una noche de campamento
##   summary(run)              -> días, peleas y muertes para el fin de partida
##
## QUÉ ES MEDIDO Y QUÉ ES SUPUESTO (ver `docs/m3-partida.md`):
##   - precios y factores de venta: `Economy.price` (medido con supuestos
##     marcados en `economy.gd`);
##   - curación: `heal rate mult` 0.25 (medido); que una noche sea un pase por
##     parte es DISEÑO;
##   - `base_price` de un recluta: no hay campo de contratación en el FCS, así
##     que el precio es la base (hipótesis) + el valor de compra de su equipo
##     (`Economy`, medido);
##   - la calidad del set enemigo sube 4 por día desde la del origen: DISEÑO.

const RUN := preload("res://scripts/run_state.gd")
const ORIGINS := preload("res://scripts/origins.gd")
const ECON := preload("res://scripts/economy.gd")
const F := preload("res://scripts/fighter.gd")
const FP := preload("res://scripts/faction_profile.gd")
const TEXT := preload("res://scripts/text_pack.gd")
const PROG := preload("res://scripts/progression.gd")
const WM := preload("res://scripts/world_map.gd")

## Relación de facción con la que se compra y se vende: la plaza NO tiene facción
## de P1 modelada, así que se usa 0 (neutro) en vez de inventar una.
const MARKET_RELATION := 0.0
## La calidad del set enemigo sube esto por día (DISEÑO, no dato).
const DAY_QUALITY_STEP := 4.0
const ENEMY_QUALITY_CAP := 90.0
## Bolsa por pelear (DISEÑO): la arena de La Pausa paga por presentarse, gane o
## pierda. Sin esto, "Sin nada" (0 dinero y puños de ~2.7 de daño bruto) no
## tendría forma de comprar su primera arma. No hay campo de bolsa en el FCS.
const PURSE_WIN := 120
const PURSE_LOSS := 50
## Preset de la escuadra por día (DISEÑO): la arena crea a todos con
## `retired_soldier`; el modo partida los escala con plantillas medidas.
const ENEMY_PRESET_EARLY := "15"
const ENEMY_PRESET_MID := "30"
const ENEMY_PRESET_LATE := "retired_soldier"
const ENEMY_COUNT_MAX := 4

## --- Tiendas medidas (carril CE) --------------------------------------------
## Ids de `economy.json` (`SQUAD_TEMPLATE` con `vendors`) que se usan cuando el
## pueblo medido no declara tiendas propias. Es el catálogo de un puesto de
## trueque: puesto, plaza, caravana, hospital, armería, ropa y bar.
const MARKET_SHOPS := ["outpost_crew", "shop_trade_adv", "caravan", "hospital",
		"shop_weapons_uc", "shop_armor_uc", "shop_bar"]
## Ofertas que aportan las tiendas medidas (además del puesto propio). El HUD
## del campamento tiene teclas 1..9, así que la lista ENTERA no pasa de
## `SHOP_LIST_MAX`.
const MARKET_OFFERS := 5
const SHOP_LIST_MAX := 9
## Stock por oferta (DISEÑO: no hay campo de existencias por ítem en el volcado;
## la tienda trae `vendor_money` y `refresh_hours`, no unidades).
const STOCK_MIN := 1
const STOCK_MAX := 3
## Calidad de la pieza de armadura que pone la tienda (DISEÑO: el volcado no
## tiene nivel de mercancía; `docs/m2-economia.md` §2).
const SHOP_QUALITY_MIN := 25
const SHOP_QUALITY_MAX := 85
## Multiplicador de precio por calidad (DISEÑO: no hay campo medido que ligue
## calidad y valor; `m1-armor-grades.md` mide la resistencia, no el precio).
const QUALITY_PRICE_MIN := 0.6
const QUALITY_PRICE_MAX := 1.4


# --- Economía del campamento ------------------------------------------------

## Precio de compra de un id base (catálogo). `{}` si no existe.
static func buy_price(item_id: String) -> Dictionary:
	return ECON.price(F.base_item_id(item_id), MARKET_RELATION, true)


## Precio de venta de un id que sale del botín (`loot = true`, factor medido).
static func sell_price(item_id: String) -> Dictionary:
	return ECON.price(F.base_item_id(item_id), MARKET_RELATION, false,
			{"loot": true})


## Vende TODO lo vendible del baúl. Lo que no tiene precio se queda (no se
## destruye): devuelve `{ok, sold, total, money, skipped}`.
static func sell_loot(run) -> Dictionary:
	var out := {"ok": false, "sold": [], "total": 0, "money": int(run.money),
			"skipped": [], "error": ""}
	if run.over:
		out["error"] = "la partida terminó"
		return out
	if run.inventory.is_empty():
		out["error"] = "no hay botín que vender"
		return out
	var total := 0
	for item_id in run.stash_ids():
		var qty: int = int(run.stash_count(String(item_id)))
		var price := sell_price(String(item_id))
		var unit := int(price.get("sell", 0))
		if price.is_empty() or unit <= 0:
			out["skipped"].append(String(item_id))
			continue
		var subtotal := unit * qty
		total += subtotal
		out["sold"].append({"id": String(item_id), "qty": qty,
				"unit_price": unit, "total": subtotal})
		run.stash_take(String(item_id), qty)
	run.money += total
	out["ok"] = total > 0
	out["total"] = total
	out["money"] = run.money
	if total <= 0:
		out["error"] = "el botín no tiene precio de venta"
		return out
	run.log("vendido botín por $%d" % total)
	return out


## Lista de la tienda para el HUD y las teclas. `opts` (todo opcional):
##   shop_ids   Array de ids de `economy.json` (por defecto, las tiendas del
##              pueblo donde se acampa; si no hay, `MARKET_SHOPS`)
##   max_offers int (por defecto `MARKET_OFFERS`)
##   stock      Dictionary `stored_id -> unidades` que el llamador conserva entre
##              aperturas (lo que ya se compró se descuenta)
##
## El PUESTO PROPIO (`origins.json`) va delante y siempre está: es lo que vende
## La Pausa (curación, comida, un arma barata) y no depende del pueblo. Detrás
## van ofertas de las listas MEDIDAS: `SQUAD_TEMPLATE` del pueblo → `VENDOR_LIST`
## → productos, con precio de `Economy`, stock y —en armadura— calidad. Si no hay
## dato de tienda se queda la lista corta (respaldo).
static func shop_offers(run, opts := {}) -> Array:
	var options: Dictionary = opts if opts is Dictionary else {}
	var ledger = options.get("stock", null)
	var ledger_ok := ledger is Dictionary
	var money := int(run.money) if run != null else 0
	var out: Array = []
	var index := 0
	var seen := {}
	for entry in ORIGINS.shop():
		if not (entry is Dictionary):
			continue
		var item_id := String((entry as Dictionary).get("id", ""))
		var qty := int((entry as Dictionary).get("qty", 1))
		var quality = (entry as Dictionary).get("quality", null)
		var stored := _stored_id(item_id, quality)
		var base_stock := maxi(1, qty)
		var stock := base_stock
		if ledger_ok:
			stock = maxi(0, int((ledger as Dictionary).get(stored, base_stock)))
		if stock <= 0:
			continue
		var price := buy_price(item_id)
		var unit := int(price.get("buy", 0))
		out.append(_offer(index, item_id, stored,
				String((entry as Dictionary).get("label", item_id)), qty, quality,
				unit, stock, "stall", "la_pausa", money))
		seen[stored] = true
		index += 1
	# Tiendas medidas del pueblo (o el catálogo de respaldo).
	var shop_ids: Array = options.get("shop_ids", _shop_ids_for(run))
	if shop_ids.is_empty():
		shop_ids = MARKET_SHOPS.duplicate()
	var wanted := maxi(0, int(options.get("max_offers", MARKET_OFFERS)))
	var total_cap := mini(SHOP_LIST_MAX, ORIGINS.shop().size() + wanted)
	var candidates := _shop_candidates(run, shop_ids)
	for candidate in candidates:
		if out.size() >= total_cap:
			break
		var item_id := String((candidate as Dictionary).get("id", ""))
		var quality = (candidate as Dictionary).get("quality", null)
		var stored := _stored_id(item_id, quality)
		if seen.has(stored):
			continue
		var base_stock := int((candidate as Dictionary).get("stock", STOCK_MIN))
		var stock := base_stock
		if ledger_ok:
			stock = maxi(0, int((ledger as Dictionary).get(stored, base_stock)))
		if stock <= 0:
			continue
		var price := ECON.price(item_id, MARKET_RELATION, true,
				{"town_id": _town_id(run)})
		var unit := int(price.get("buy", 0))
		if quality != null:
			unit = maxi(1, int(roundf(float(unit)
					* quality_price_mult(float(quality)))))
		if unit <= 0:
			continue
		var label := String((candidate as Dictionary).get("name", item_id))
		if quality != null:
			label = "%s (calidad %d)" % [label, int(quality)]
		out.append(_offer(index, item_id, stored, label, 1, quality, unit, stock,
				"shop", String((candidate as Dictionary).get("shop", "")), money))
		seen[stored] = true
		index += 1
	return out


static func _offer(index: int, item_id: String, stored: String, label: String,
		qty: int, quality, unit: int, stock: int, source: String,
		shop_id: String, money := 0) -> Dictionary:
	return {
		"index": index,
		"id": item_id,
		"stored_id": stored,
		"label": label,
		"qty": qty,
		"quality": quality,
		"unit_price": unit,
		"total": unit * qty,
		"affordable": int(money) >= unit * qty,
		"stock": stock,
		"source": source,
		"shop": shop_id,
	}


## `armadura@nivel` para una pieza con calidad, id pelado para el resto.
static func _stored_id(item_id: String, quality) -> String:
	if quality == null:
		return item_id
	return "%s@%d" % [item_id, int(quality)]


## Multiplicador de precio por calidad 0..100 (DISEÑO, ver cabecera).
static func quality_price_mult(quality: float) -> float:
	var t := clampf(quality, 0.0, 100.0) / 100.0
	return QUALITY_PRICE_MIN + (QUALITY_PRICE_MAX - QUALITY_PRICE_MIN) * t


## ¿Esta tienda vende ese ítem? (producto resuelto de alguno de sus vendedores).
## Lo usa la auditoría de integración para defender cada oferta con el dato.
static func shop_has_product(shop_id: String, item_id: String) -> bool:
	var shop: Dictionary = ECON.shop_by_id(shop_id)
	if shop.is_empty():
		return false
	for vendor_id in shop.get("vendors", []):
		for product in ECON.vendor_items(String(vendor_id)):
			if product is Dictionary \
					and String((product as Dictionary).get("id", "")) == item_id:
				return true
	return false


## Tiendas MEDIDAS del pueblo donde acampa la partida (`WorldMap.town().shops`),
## sin las que no son comercio (`is_trader = false`). `[]` si no hay dato.
static func _shop_ids_for(run) -> Array:
	var out: Array = []
	if run == null:
		return out
	var town_id := _town_id(run)
	if town_id == "":
		return out
	var record: Dictionary = WM.town(town_id)
	if record.is_empty():
		return out
	for shop in record.get("shops", []):
		if not (shop is Dictionary):
			continue
		if not bool((shop as Dictionary).get("is_trader", false)):
			continue
		var shop_id := String((shop as Dictionary).get("id", ""))
		if shop_id == "" or ECON.shop_by_id(shop_id).is_empty():
			continue
		if not out.has(shop_id):
			out.append(shop_id)
	return out


static func _town_id(run) -> String:
	if run == null:
		return ""
	var current := String(run.current_town)
	return current if current != "" else String(run.home_town)


## Productos de las tiendas dadas que existen de verdad en nuestras tablas, sin
## repetir id, en orden determinista (hash de semilla|día|viajes|tienda|id).
## Cada entrada lleva la calidad que la tienda le pone a una armadura.
static func _shop_candidates(run, shop_ids: Array) -> Array:
	var out: Array = []
	var seen := {}
	var seed_value := int(run.seed) if run != null else 0
	var day := int(run.day) if run != null else 1
	var trips := int(run.trips) if run != null else 0
	for raw_shop in shop_ids:
		var shop_id := String(raw_shop)
		var shop: Dictionary = ECON.shop_by_id(shop_id)
		if shop.is_empty():
			continue
		for vendor_id in shop.get("vendors", []):
			for product in ECON.vendor_items(String(vendor_id)):
				if not (product is Dictionary):
					continue
				if not bool((product as Dictionary).get("resolved", false)):
					continue
				var item_id := String((product as Dictionary).get("id", ""))
				if item_id == "" or seen.has(item_id):
					continue
				if float((product as Dictionary).get("base_value", 0)) <= 0.0:
					continue
				if not F.is_known_item(item_id):
					continue
				# `products` de un mismo vendedor repiten ids: cuenta uno.
				seen[item_id] = true
				var signature := "%d|%d|%d|%s|%s" % [seed_value, day, trips,
						shop_id, item_id]
				var quality = null
				if not F.armor_record(item_id).is_empty():
					quality = _quality_for(signature)
				out.append({
					"id": item_id,
					"name": String((product as Dictionary).get("name", item_id)),
					"shop": shop_id,
					"vendor": String(vendor_id),
					"quality": quality,
					"stock": STOCK_MIN + _hash("stock|" + signature)
							% (STOCK_MAX - STOCK_MIN + 1),
					"order": _hash(signature),
				})
	out.sort_custom(func(a, b):
		var ha := int((a as Dictionary).get("order", 0))
		var hb := int((b as Dictionary).get("order", 0))
		if ha != hb:
			return ha < hb
		return String(a.get("id", "")) < String(b.get("id", "")))
	return out


## Calidad 25..85 determinista (DISEÑO): la misma semilla y el mismo día dan la
## misma pieza con la misma calidad.
static func _quality_for(signature: String) -> int:
	var span := SHOP_QUALITY_MAX - SHOP_QUALITY_MIN
	return SHOP_QUALITY_MIN + _hash("q|" + signature) % (span + 1)


## Compra una oferta de `shop_offers`. `opts.stock` (Dictionary, opcional) es el
## libro de existencias del llamador: se descuenta lo comprado para que la lista
## siguiente no vuelva a ofrecer lo que ya no hay. Devuelve
## `{ok, offer, money, equipped, stock, error}`.
static func buy(run, offer: Dictionary, opts := {}) -> Dictionary:
	var out := {"ok": false, "offer": offer, "money": int(run.money), "error": "",
			"equipped": false, "stock": int(offer.get("stock", 0))}
	if run.over:
		out["error"] = "la partida terminó"
		return out
	if offer.is_empty():
		out["error"] = "oferta vacía"
		return out
	var total := int(offer.get("total", -1))
	var qty := int(offer.get("qty", 0))
	var stored := String(offer.get("stored_id", ""))
	if total < 0 or qty < 1 or stored == "":
		out["error"] = "oferta mal formada"
		return out
	var stock := int(offer.get("stock", 1))
	if stock < qty:
		out["error"] = "sin stock: quedan %d y se piden %d" % [stock, qty]
		return out
	if int(run.money) < total:
		out["error"] = "$%d no alcanza para $%d" % [int(run.money), total]
		return out
	if not F.is_known_item(stored):
		out["error"] = "id desconocido: " + stored
		return out
	run.money -= total
	run.stash_add(stored, qty)
	# Existencias: la oferta y el libro del llamador.
	offer["stock"] = stock - qty
	out["stock"] = int(offer["stock"])
	var ledger = null
	if opts is Dictionary:
		ledger = opts.get("stock", null)
	if ledger is Dictionary:
		(ledger as Dictionary)[stored] = int(offer["stock"])
	if bool(offer.get("equip", true)) and qty == 1:
		out["equipped"] = _equip_bought(run, stored)
	out["ok"] = true
	out["money"] = run.money
	run.log("comprado %s ×%d por $%d%s" % [stored, qty, total,
			" (equipado)" if bool(out["equipped"]) else ""])
	return out


## Equipa del baúl el id indicado, usando `Fighter.equip_from_inventory` (que
## devuelve al inventario lo que llevaba puesto). El baúl es la fuente del
## campamento; lo que el luchador llevaba vuelve a él. `{ok, item, error}`.
static func equip_from_stash(run, item_id: String) -> Dictionary:
	var out := {"ok": false, "item": item_id, "error": ""}
	var fighter = run.p1()
	if fighter == null:
		out["error"] = "sin luchador activo"
		return out
	if run.stash_count(item_id) <= 0:
		out["error"] = "no está en el baúl: " + item_id
		return out
	run.stash_take(item_id, 1)
	var picked: Dictionary = fighter.pick_up({"id": item_id, "qty": 1})
	if int(picked.get("count", 0)) <= 0:
		run.stash_add(item_id, 1)
		out["error"] = "id no válido: " + item_id
		return out
	if not fighter.equip_from_inventory(item_id):
		_return_inventory(run, fighter)
		out["error"] = "no se puede equipar: " + item_id
		return out
	_return_inventory(run, fighter)
	out["ok"] = true
	run.log("equipado " + item_id)
	return out


## Vuelca el inventario del luchador al baúl (lo usa la compra/equipado).
static func _return_inventory(run, fighter) -> void:
	for item_id in fighter.inventory.keys():
		run.stash_add(String(item_id), int(fighter.inventory[item_id]))
	fighter.inventory.clear()


## Al comprar: un arma se equipa si es mejor que la que hay (o no hay) y una
## pieza de armadura si su slot está vacío. Comprar el botiquín o la comida no
## equipa nada. `true` si el activo salió armado/vestido.
static func _equip_bought(run, stored_id: String) -> bool:
	var base := F.base_item_id(stored_id)
	var fighter = run.p1()
	if fighter == null:
		return false
	if not F.weapon_record(base).is_empty():
		var fresh: Dictionary = F.resolve_weapon(stored_id)
		if fresh.is_empty():
			return false
		if not fighter.weapon.is_empty() \
				and float(fresh.get("value", 0)) <= float(fighter.weapon.get("value", 0)):
			return false
		return bool(equip_from_stash(run, stored_id).get("ok", false))
	if not F.armor_record(base).is_empty():
		var piece: Dictionary = F.resolve_armor_piece(stored_id)
		if piece.is_empty():
			return false
		var slot := String(piece.get("slot", ""))
		if slot == "":
			return false
		var current = fighter.armor_by_slot.get(slot, {})
		if current is Dictionary and not (current as Dictionary).is_empty():
			return false
		return bool(equip_from_stash(run, stored_id).get("ok", false))
	return false


# --- Tratamiento -------------------------------------------------------------

const BANDAGE_ID := "basic_first_aid_kit"
const MEDKIT_ID := "standard_first_aid_kit"


## Trata al activo con lo que haya en el baúl, por la misma prioridad que la
## arena: si sangra, venda; si no, botiquín en la parte más dañada. Consume UNA
## unidad del baúl (el modelo de `Fighter` no descuenta cargos; la partida sí).
## Devuelve el dict de `apply_treatment` más `{consumed, item_id}`.
static func treat(run) -> Dictionary:
	var fighter = run.p1()
	if fighter == null:
		return {"ok": false, "error": "sin luchador activo"}
	if fighter.is_dead():
		return {"ok": false, "error": "P1 está muerto"}
	if fighter.bleed_rate > 0.0:
		if run.stash_count(BANDAGE_ID) <= 0:
			return {"ok": false, "error": "no hay venda (" + BANDAGE_ID + ") en el baúl"}
		run.stash_take(BANDAGE_ID, 1)
		var res: Dictionary = fighter.apply_treatment(BANDAGE_ID)
		if not bool(res.get("ok", false)):
			run.stash_add(BANDAGE_ID, 1)   # no se gastó
			return res
		res["consumed"] = 1
		res["item_id"] = BANDAGE_ID
		var xp: Dictionary = PROG.award(run, fighter, "treat")
		res["levelups"] = xp.get("levelups", [])
		run.log("venda: sangrado detenido%s" % [
				"" if String(xp.get("text", "")) == "" else " · " + String(xp["text"])])
		return res
	var part: String = fighter.worst_damaged_part()
	if part == "":
		return {"ok": false, "error": "no hay heridas abiertas ni partes dañadas"}
	if run.stash_count(MEDKIT_ID) <= 0:
		return {"ok": false, "error": "no hay botiquín (" + MEDKIT_ID + ") en el baúl"}
	run.stash_take(MEDKIT_ID, 1)
	var res2: Dictionary = fighter.apply_treatment(MEDKIT_ID, part)
	if not bool(res2.get("ok", false)):
		run.stash_add(MEDKIT_ID, 1)
		return res2
	res2["consumed"] = 1
	res2["item_id"] = MEDKIT_ID
	# Curar sube `medic` (progresión por uso, carril BU).
	var xp: Dictionary = PROG.award(run, fighter, "treat")
	res2["levelups"] = xp.get("levelups", [])
	run.log("botiquín en %s: +%.1f%s" % [part, float(res2.get("healed", 0.0)),
			"" if String(xp.get("text", "")) == "" else " · " + String(xp["text"])])
	return res2


# --- Prótesis en campaña (carril CE) -----------------------------------------
## La prótesis del ORIGEN vivía como una nota en `RunState.prosthetics` y nadie
## la ponía en el `Fighter`: un Chatarrero con brazo de chatarra peleaba con el
## muñón. Aquí se instala desde el campamento (tecla `9`) con la API de estado de
## `fighter.gd` (`attach_prosthetic`), que ya valida parte amputada, lado y
## `engineer` mínimo, y se descuenta la unidad de donde salió (lista del origen o
## baúl).
##
## VÍA: `attach_prosthetic()` y no `install_prosthetic_from_inventory()` porque el
## inventario de campaña es el BAÚL (`RunState.inventory`): pasar la pieza al
## inventario del luchador solo para consumirla dejaría dos fuentes de verdad.
## `install_prosthetic_from_inventory` sigue siendo la vía del inventario del
## `Fighter` (arena/tests).

const PX := preload("res://scripts/prosthetics.gd")
## Tier de la prótesis que se deduce cuando la entrada no trae id de catálogo.
const DEFAULT_PROSTHETIC_TIER := "scrap"


## Id de CATÁLOGO de una prótesis de la partida. Acepta un id (`"scrap_left_arm"`)
## o una entrada de `run.prosthetics` (`{slot, id, name}`).
##
## `origins.json` guarda un id que no está en `prosthetics.json`
## (`scrap_prosthetic`): cuando eso pasa, la entrada se resuelve a la pieza más
## barata de su `slot` (tier `scrap`). Es un PUENTE de código, no un dato: el id
## resuelto se pinta en el HUD y en el mensaje de la instalación.
static func prosthetic_id_for(entry) -> String:
	var raw := ""
	var part := ""
	if entry is String:
		raw = String(entry)
	elif entry is Dictionary:
		raw = String((entry as Dictionary).get("id", ""))
		part = String((entry as Dictionary).get("slot",
				(entry as Dictionary).get("part", "")))
	if raw != "" and PX.has(raw):
		return raw
	if part == "":
		return ""
	return _cheapest_prosthetic(part, DEFAULT_PROSTHETIC_TIER)


static func _cheapest_prosthetic(part: String, tier := "") -> String:
	var best := ""
	var best_price := 1 << 30
	for rec in PX.for_part(part):
		if not (rec is Dictionary):
			continue
		if tier != "" and String((rec as Dictionary).get("tier", "")) != tier:
			continue
		var price := int((rec as Dictionary).get("price", 0))
		if price < best_price:
			best_price = price
			best = String((rec as Dictionary).get("id", ""))
	return best


## Prótesis que la partida puede instalar: las del origen que siguen pendientes
## (`RunState.prosthetics`) y las que están en el baúl. Deduplica por id de
## catálogo (suma unidades) y dice, para cada una, si el activo puede llevarla.
## Devuelve `[{index, id, part, part_short, name, source, qty, can_attach,
## reason, origin_id, tier, price}]`.
static func prosthetic_offers(run) -> Array:
	var out: Array = []
	if run == null:
		return out
	var fighter = run.p1()
	var index := 0
	var by_id := {}
	for entry in run.prosthetics:
		var origin_id := ""
		if entry is Dictionary:
			origin_id = String((entry as Dictionary).get("id", ""))
		var id := prosthetic_id_for(entry)
		if id == "" or by_id.has(id):
			continue
		var offer := _prosthetic_offer(index, id, "origen", 1, origin_id, fighter,
				run)
		by_id[id] = offer
		out.append(offer)
		index += 1
	for item_id in run.stash_ids():
		if not PX.has(String(item_id)):
			continue
		var id := String(item_id)
		var qty: int = run.stash_count(id)
		if by_id.has(id):
			# La misma pieza en el origen y en el baúl: una sola fila, dos unidades.
			var existing: Dictionary = by_id[id]
			existing["qty"] = int(existing["qty"]) + qty
			existing["source"] = "origen+baúl"
			continue
		var offer := _prosthetic_offer(index, id, "baúl", qty, "", fighter, run)
		by_id[id] = offer
		out.append(offer)
		index += 1
	return out


static func _prosthetic_offer(index: int, id: String, source: String, qty: int,
		origin_id: String, fighter, run) -> Dictionary:
	var part := String(PX.part_of(id))
	var can := false
	var reason := ""
	if fighter == null:
		reason = "sin luchador activo"
	elif fighter.is_dead():
		reason = "el activo está muerto"
	elif not (fighter as Object).is_severed(part):
		reason = "parte sana: solo se instala en un miembro amputado"
	elif fighter.has_prosthetic(part):
		reason = "la parte ya lleva %s" % String(fighter.prosthetic_of(part))
	else:
		can = bool(fighter.can_attach_prosthetic(part, id))
		if not can:
			reason = "ingeniería insuficiente: %s pide %d y hay %d" % [
					String(PX.requires_skill_id(id)),
					PX.requires_skill_level(id),
					roundi(fighter.skill(PX.requires_skill_id(id)))]
	return {
		"index": index,
		"id": id,
		"part": part,
		"part_short": String(F.PART_SHORT.get(part, part)),
		"name": PX.label(id),
		"source": source,
		"qty": qty,
		"can_attach": can,
		"reason": reason,
		"origin_id": origin_id,
		"tier": String(PX.tier_of(id)),
		"price": PX.price_of(id),
	}


## Instala la prótesis `item_id` (id de catálogo) en el activo. `part` vacío = la
## que declara el catálogo. Devuelve el dict de `attach_prosthetic` más
## `{removed, source, error}`. Si no se puede (parte sana, lado contrario,
## `engineer` corto, ya lleva una), NO muta nada y `error` lo explica.
static func install_prosthetic(run, item_id: String, part := "") -> Dictionary:
	var out := {"ok": false, "id": item_id, "part": part, "removed": "",
			"source": "", "error": ""}
	if run == null:
		out["error"] = "sin partida"
		return out
	if run.over:
		out["error"] = "la partida terminó"
		return out
	var fighter = run.p1()
	if fighter == null:
		out["error"] = "sin luchador activo"
		return out
	if fighter.is_dead():
		out["error"] = "P1 está muerto"
		return out
	if not PX.has(item_id):
		out["error"] = "prótesis desconocida: " + item_id
		return out
	var target := part if part != "" else String(PX.part_of(item_id))
	var res: Dictionary = fighter.attach_prosthetic(target, item_id)
	if not bool(res.get("ok", false)):
		out["error"] = String(res.get("error", "no se pudo instalar"))
		return out
	# La unidad sale de donde estaba: primero la lista del origen, luego el baúl.
	var origin_index := -1
	for i in run.prosthetics.size():
		if prosthetic_id_for(run.prosthetics[i]) == item_id:
			origin_index = i
			break
	if origin_index >= 0:
		var entry = run.prosthetics[origin_index]
		out["removed"] = String((entry as Dictionary).get("id", item_id)) \
				if entry is Dictionary else item_id
		run.prosthetics.remove_at(origin_index)
		out["source"] = "origen"
	elif run.stash_take(item_id, 1):
		out["removed"] = item_id
		out["source"] = "baúl"
	else:
		# No debería pasar (se comprobó al ofrecer), pero no se deja media
		# instalación: se deshace y se informa.
		fighter.detach_prosthetic(target)
		out["error"] = "la prótesis no estaba ni en el origen ni en el baúl"
		return out
	for key in ["name", "part_max_before", "part_max_after", "requires_skill",
			"skill_level", "skill_required"]:
		if res.has(key):
			out[key] = res[key]
	out["ok"] = true
	out["part"] = target
	out["penalty"] = PX.skill_penalty(item_id)
	run.log("prótesis %s en %s (%s)" % [item_id, target, String(out["source"])])
	return out


## Texto de la prótesis ACTIVA por parte con su penalización (HUD). "-" si no
## lleva ninguna.
static func prosthetics_text(run) -> String:
	if run == null:
		return "-"
	var fighter = run.p1()
	if fighter == null:
		return "-"
	var ids: Array = fighter.prosthetic_ids()
	if ids.is_empty():
		return "-"
	var bits: Array = []
	for part in F.PROSTHETIC_PARTS:
		if not fighter.has_prosthetic(part):
			continue
		var id: String = fighter.prosthetic_of(part)
		bits.append("%s %s (%s)" % [String(F.PART_SHORT.get(part, part)), id,
				_prosthetic_penalty_text(id)])
	return " · ".join(bits)


## Penalización de una pieza en palabras: "−15 % skills físicas, capacidad ×1.5,
## fuerza ×0.85, velocidad ×0.85".
static func _prosthetic_penalty_text(id: String) -> String:
	var bits: Array = []
	var penalty := PX.skill_penalty(id)
	if penalty > 0.0:
		bits.append("−%d %% skills físicas" % roundi(penalty * 100.0))
	var cap := PX.capacity_multiplier(id)
	if not is_equal_approx(cap, 1.0):
		bits.append("capacidad ×%.2f" % cap)
	var strength := PX.strength_factor(id)
	if not is_equal_approx(strength, 1.0):
		bits.append("fuerza ×%.2f" % strength)
	var move := PX.move_factor(id)
	if not is_equal_approx(move, 1.0):
		bits.append("velocidad ×%.2f" % move)
	return ", ".join(bits) if not bits.is_empty() else "sin penalización"


# --- Reclutamiento -----------------------------------------------------------

## Oferta de recluta: rol y nombre deterministas por `seed + offers_made + día`,
## facción del tema del origen y precio = base del rol + valor de compra del
## equipo (`Economy`). `verified = false` porque la base es una hipótesis.
static func recruit_offer(run) -> Dictionary:
	var out := {"ok": false, "error": "", "role": "", "role_name": "", "name": "",
			"faction": "", "price": 0, "parts": [], "line": "", "verified": false}
	if run.over:
		out["error"] = "la partida terminó"
		return out
	if not run.can_recruit():
		out["error"] = "campamento lleno (tope %d)" % RUN.ROSTER_CAP
		return out
	var roles: Dictionary = ORIGINS.recruit_roles()
	if roles.is_empty():
		out["error"] = "origins.json sin roles de recluta"
		return out
	var role_ids: Array = roles.keys()
	role_ids.sort()
	var pick := _hash("%d|%d|%d" % [int(run.seed), int(run.offers_made), int(run.day)]) \
			% role_ids.size()
	var role_id := String(role_ids[pick])
	var role: Dictionary = roles[role_id]
	var faction := String(run.origin.get("recruit_faction", ""))
	if faction == "" or not FP.has_faction(faction):
		faction = ""
	var parts: Array = []
	var price := int(role.get("base_price", 0))
	var weapon := String(role.get("weapon", ""))
	if weapon != "":
		var wp := buy_price(weapon)
		var w := int(wp.get("buy", 0))
		price += w
		parts.append({"kind": "arma", "id": weapon, "price": w})
	for piece in role.get("armor", []):
		var ap := buy_price(String(piece))
		var amount := int(ap.get("buy", 0))
		price += amount
		parts.append({"kind": "armadura", "id": String(piece), "price": amount})
	out["ok"] = true
	out["role"] = role_id
	out["role_name"] = String(role.get("name", role_id))
	out["name"] = _recruit_name(run.seed + int(run.offers_made) * 7)
	out["faction"] = faction
	out["price"] = price
	out["parts"] = parts
	out["line"] = _recruit_line(faction, run)
	return out


## Paga la oferta y mete al recluta en el roster. Devuelve
## `{ok, member, price, money, error}`.
static func recruit(run, offer: Dictionary) -> Dictionary:
	var out := {"ok": false, "member": {}, "price": int(offer.get("price", 0)),
			"money": int(run.money), "error": ""}
	if not bool(offer.get("ok", false)):
		out["error"] = String(offer.get("error", "oferta inválida"))
		return out
	if not run.can_recruit():
		out["error"] = "campamento lleno (tope %d)" % RUN.ROSTER_CAP
		return out
	var price := int(offer.get("price", 0))
	if int(run.money) < price:
		out["error"] = "$%d no alcanza para $%d" % [int(run.money), price]
		return out
	var role_id := String(offer.get("role", ""))
	var role: Dictionary = ORIGINS.recruit_role(role_id)
	if role.is_empty():
		out["error"] = "rol desconocido: " + role_id
		return out
	var preset := String(role.get("stat_preset", ""))
	var name := String(offer.get("name", "?"))
	var faction := String(offer.get("faction", ""))
	var weapon := String(role.get("weapon", ""))
	var armor: Array = []
	for piece in role.get("armor", []):
		armor.append(String(piece))
	var fighter = RUN.make_fighter(name, weapon, armor, preset, faction,
			int(run.seed) + int(run.offers_made) * RUN.SEED_STEP + 1)
	var added: Dictionary = run.add_member(fighter, name, role_id, faction, preset,
			price)
	if not bool(added.get("ok", false)):
		out["error"] = String(added.get("error", "no se pudo añadir"))
		return out
	run.money -= price
	run.offers_made += 1
	run.log("se une %s (%s) por $%d" % [name, String(role.get("name", role_id)), price])
	out["ok"] = true
	out["member"] = run.member(String(added.get("slot", "")))
	out["money"] = run.money
	return out


static func _recruit_name(seed_value: int) -> String:
	var doc: Dictionary = ORIGINS.names()
	var first: Array = doc.get("first", [])
	var last: Array = doc.get("last", [])
	if first.is_empty():
		return "Recluta"
	var name := String(first[_hash("f|" + str(seed_value)) % first.size()])
	if not last.is_empty():
		name += " " + String(last[_hash("l|" + str(seed_value)) % last.size()])
	return name


## Frase propia del pack colombiano para el NPC ('' si no hay o no existe la
## facción). NUNCA texto de Kenshi: el pack es del proyecto.
static func _recruit_line(faction: String, run) -> String:
	if faction == "":
		return ""
	var res: Dictionary = TEXT.line(faction, "greeting",
			int(run.seed) + int(run.offers_made) * 13,
			{"player": "usted", "town": "La Pausa", "faction": "esta gente"})
	return String(res.get("text", "")) if bool(res.get("ok", false)) else ""


# --- Combate -----------------------------------------------------------------

## Qué llevar a la arena y con qué enemigo. No toca la partida.
##
## Carril BU: si hay un encuentro de viaje pendiente (`run.pending_encounter`),
## la facción del DESTINO manda (doctrina + arma + voz) y la escuadra sale del
## árbitro para ese pueblo. Sin encuentro, manda la facción del origen
## (`first_fight.faction`) con la escala de siempre por día.
static func battle_setup(run) -> Dictionary:
	var entry: Dictionary = run.active_member()
	var fighter = run.p1()
	if fighter == null or entry.is_empty():
		return {"ok": false, "error": "sin luchador activo"}
	var fight = run.origin.get("first_fight", {})
	if not (fight is Dictionary):
		fight = {}
	var base_quality := float((fight as Dictionary).get("enemy_quality", 30.0))
	var quality := clampf(base_quality + float(maxi(0, int(run.day) - 1))
			* DAY_QUALITY_STEP, 0.0, ENEMY_QUALITY_CAP)
	var label := ""
	if int(run.battles) == 0:
		label = String((fight as Dictionary).get("label", ""))
	if label == "":
		label = "Pelea del día %d" % int(run.day)
	var day_index := maxi(0, int(run.day) - 1)
	var enemy_preset := ENEMY_PRESET_LATE
	if day_index <= 1:
		enemy_preset = ENEMY_PRESET_EARLY
	elif day_index <= 4:
		enemy_preset = ENEMY_PRESET_MID
	var enemies := clampi(1 + int(day_index / 2), 1, ENEMY_COUNT_MAX)
	var reserves: Array = []
	for i in range(1, run.roster.size()):
		var member: Dictionary = run.roster[i]
		if member.fighter.is_ko() or member.fighter.is_dead():
			continue
		reserves.append({"slot": String(member.get("slot", "")),
				"name": String(member.get("name", "?"))})

	# Facción enemiga: destino si hay encuentro, origen si no.
	var theme := String((fight as Dictionary).get("faction", ""))
	var measured := String(FP.measured_faction(theme).get("id", ""))
	var role := "default"
	var seed_value := int(run.seed) + int(run.day) * RUN.SEED_STEP
	var loot_tier := ""
	var encounter: Dictionary = run.pending_encounter
	if not encounter.is_empty():
		theme = String(encounter.get("theme_faction", theme))
		measured = String(encounter.get("measured_faction", measured))
		var squad = encounter.get("squad", {})
		if squad is Dictionary and not (squad as Dictionary).is_empty():
			role = String((squad as Dictionary).get("role", "default"))
			seed_value = int((squad as Dictionary).get("seed", seed_value))
			enemies = clampi(int((squad as Dictionary).get("size", enemies)), 1,
					ENEMY_COUNT_MAX)
			var squad_faction := String((squad as Dictionary).get("faction", ""))
			if squad_faction != "":
				measured = squad_faction
		loot_tier = String(encounter.get("loot_tier", ""))
		label = "Encuentro en %s" % String(encounter.get("name",
				encounter.get("town", "")))
	if loot_tier == "":
		loot_tier = "low"
	if theme != "" and measured == "":
		measured = theme

	return {
		"ok": true,
		"label": label,
		"day": int(run.day),
		"enemy_quality": quality,
		"enemy_preset": enemy_preset,
		"enemies": enemies,
		"enemy_faction": theme,
		"enemy_measured": measured,
		"enemy_role": role,
		"enemy_seed": seed_value,
		"loot_tier": loot_tier,
		"encounter": not encounter.is_empty(),
		"p1": {
			"name": String(entry.get("name", "P1")),
			"gear": fighter.serialize(),
			"combat": fighter.serialize_combat(),
			"preset": String(entry.get("stat_preset", "")),
			"faction": String(entry.get("faction", "")),
			"skills": fighter.skills.duplicate(true),
		},
		"reserves": reserves,
	}


## Cierra una pelea: traslada TODO el botín de los luchadores al baúl, cuenta la
## pelea, deja las heridas (ya viven en el `Fighter`), sube el día y descansa la
## noche. Si el activo murió, cierra la partida y NO descansa.
##
## `outcome`: "victoria" | "derrota". `stats` es `arena.combat_stats` (carril
## BU): con él se reparte el XP de la pelea por uso. Devuelve
## `{ok, outcome, day_before, day_after, loot, loot_value, wounds, died, over,
## rested, gains, levelups, text, error}`.
static func finish_battle(run, outcome := "victoria", stats := {}) -> Dictionary:
	var out := {"ok": false, "outcome": outcome, "day_before": int(run.day),
			"day_after": int(run.day), "loot": {}, "loot_value": 0,
			"wounds": {}, "died": false, "over": bool(run.over), "rested": {},
			"gains": {}, "levelups": [], "text": "", "error": ""}
	if run.over:
		out["error"] = "la partida ya terminó"
		return out
	var moved := {}
	for entry in run.roster:
		var fighter = entry.get("fighter")
		if fighter == null:
			continue
		for item_id in fighter.inventory.keys():
			var qty := int(fighter.inventory[item_id])
			if qty <= 0:
				continue
			run.stash_add(String(item_id), qty)
			moved[String(item_id)] = int(moved.get(String(item_id), 0)) + qty
		fighter.inventory.clear()
	out["loot"] = moved
	out["loot_value"] = _loot_value(moved)
	# El encuentro de viaje se consume con la pelea (haya ido como haya ido).
	run.pending_encounter = {}

	run.battles += 1
	if String(outcome) == "victoria":
		run.won += 1
	else:
		run.lost += 1

	var fighter = run.p1()
	if fighter != null and fighter.is_dead():
		run.deaths += 1
		run.over = true
		run.end_reason = "P1 murió el día %d" % int(run.day)
		out["died"] = true
		out["over"] = true
		out["wounds"] = _wounds(fighter)
		run.last_gains = []
		run.last_fight = {"outcome": String(outcome), "day": int(run.day),
				"loot": moved, "wounds": out["wounds"], "died": true}
		run.log("P1 murió el día %d" % int(run.day))
		out["ok"] = true
		return out

	# Progresión por uso (carril BU): el XP se gana en la pelea; un muerto no
	# aprende nada. Se reparte al activo que quedó en pie.
	var gains := PROG.award_battle(run, fighter, stats if stats is Dictionary else {},
			String(outcome))
	out["gains"] = gains.get("gains", {})
	out["levelups"] = gains.get("levelups", [])
	out["text"] = String(gains.get("text", ""))
	run.last_gains = (out["levelups"] as Array).duplicate(true)
	out["wounds"] = _wounds(fighter)
	var purse := PURSE_WIN if String(outcome) == "victoria" else PURSE_LOSS
	run.money += purse
	out["purse"] = purse
	run.day += 1
	out["day_after"] = int(run.day)
	run.last_fight = {"outcome": String(outcome), "day": int(out["day_before"]),
			"loot": moved, "wounds": out["wounds"], "died": false, "purse": purse}
	var health := "?"
	if fighter != null:
		health = "%.0f%%" % (100.0 * float(fighter.hp) / maxf(1.0, float(fighter.max_hp)))
	run.log("%s · vida %s · bolsa $%d · botín %s%s" % [String(outcome), health,
			purse, str(moved), "" if String(out["text"]) == ""
			else " · subió " + String(out["text"])])
	out["rested"] = rest(run, 1)
	out["over"] = bool(run.over)
	out["ok"] = true
	return out


## Una noche de campamento: cada parte dañada recupera un pase de botiquín
## (`heal rate mult` 0.25 de su capacidad, medido; que una noche sea un pase es
## diseño). Cierra el sangrado, despierta KO y recupera la sangre hasta el
## umbral. Los muertos (bandera `death`) no se tocan.
static func rest(run, days := 1) -> Dictionary:
	var out := {"ok": true, "days": int(days), "healed": {}, "woke": [],
			"stitched": []}
	for _n in maxi(1, int(days)):
		for entry in run.roster:
			var fighter = entry.get("fighter")
			if fighter == null or fighter.is_dead():
				continue
			var was_ko: bool = fighter.is_ko()
			var healed := 0.0
			for part in F.PARTS:
				var max_part := float(fighter.part_max.get(part, 0.0))
				if fighter.is_severed(part):
					# COSIDO DE CAMPAÑA (DISEÑO): una amputación de la pelea se
					# cose en el campamento y el miembro vuelve al servicio con el
					# 99 % de su capacidad dañada (un golpe lo rompe otra vez). Las
					# prótesis del carril BP sustituirán este apaño.
					fighter.part_severed[part] = false
					fighter.part_damage[part] = max_part * 0.99
					out["stitched"].append(part)
					continue
				var damage := float(fighter.part_damage.get(part, 0.0))
				if damage <= 0.0:
					continue
				var points := max_part * F.HEAL_RATE_MULT
				healed += fighter._heal_part(part, points)
			# La noche venda las heridas (la venda medida cierra todas) y
			# despierta al que quedó KO.
			fighter.wound_bleed_mult = 0.0
			fighter.bleed_rate = 0.0
			fighter.blood_ko_timer = 0.0
			fighter.ko_by_blood = false
			fighter.ko_by_stun = false
			fighter.stun = 0.0
			fighter.ko_buildup = 0.0
			fighter.stagger_timer = 0.0
			if fighter.blood < F.BLOOD_KO_THRESHOLD + 0.5:
				fighter.blood = F.BLOOD_KO_THRESHOLD + 0.5
			out["healed"][String(entry.get("name", "?"))] = healed
			if was_ko and not fighter.is_ko():
				out["woke"].append(String(entry.get("name", "?")))
	return out


## Texto de fin de partida (días, peleas, muertes).
static func summary(run) -> String:
	return run.summary_text()


# --- Utilidades --------------------------------------------------------------

## Valor de VENTA (factor de botín medido) de un montón de items.
static func _loot_value(items: Dictionary) -> int:
	var total := 0
	for item_id in items:
		var price := sell_price(String(item_id))
		total += int(price.get("sell", 0)) * int(items[item_id])
	return total


static func _wounds(fighter) -> Dictionary:
	if fighter == null:
		return {}
	var damaged := 0
	var severed: Array = []
	for part in F.PARTS:
		if float(fighter.part_damage.get(part, 0.0)) > 0.0:
			damaged += 1
		if fighter.is_severed(part):
			severed.append(part)
	return {"hp": fighter.hp, "max_hp": fighter.max_hp, "blood": fighter.blood,
			"parts_damaged": damaged, "severed": severed,
			"dead": fighter.is_dead()}


## FNV-1a de 32 bits (determinismo propio; no depende del RNG del motor).
static func _hash(text: String) -> int:
	var value := 2166136261
	for byte in text.to_utf8_buffer():
		value = (value ^ int(byte)) & 0xFFFFFFFF
		value = (value * 16777619) & 0xFFFFFFFF
	return value
