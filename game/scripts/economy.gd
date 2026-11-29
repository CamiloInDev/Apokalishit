class_name Economy
extends RefCounted
## Economia M2: catalogo de items, listas de vendedores, botin y precio.
## Carril AB. Datos: `game/data/economy.json` (`scripts/export_economy.py`).
##
## QUE ESTA MEDIDO (sale del FCS, `re/kenshi/dumps`)
## -------------------------------------------------
## - `base_value`: `long.value` de ITEM / NEST_ITEM / CONTAINER y `value` de
##   WEAPON / ARMOUR. Es el valor del registro, no un precio de tienda.
## - `trade item` (ITEM): "if true then player can always sell this item for
##   full price" (esquema del FCS). Por eso un bien de comercio no lleva el
##   recorte de botin.
## - Los multiplicadores de `type_27` (CONSTANTS): `global price mult`,
##   `trade price mult`, `trade profit margins` ("0.5 means prices range from
##   50% to 150%"), `food/clothing/armor/sword/robotics/crossbow/blueprint
##   price mult` y los cuatro `loot price mult`.
## - `ref.trade prices` de TOWN: modificador por item EN PORCENTAJE. En el
##   volcado base solo lo trae un pueblo (Stone Camp II) y el mod rebirth lo
##   replica en 6; aun asi es la unica prueba de que el motor ajusta el precio
##   por plaza (`town_price_pct()`).
## - `buy mult` de SQUAD_TEMPLATE: 0.25 en la policia y 0.5 en el gremio de
##   ladrones (`shop_buy_mult()`); el resto 1.0.
## - Listas de vendedores (`VENDOR_LIST`), tiendas (`SQUAD_TEMPLATE.ref.vendors`),
##   botin (`ITEM_PLACEMENT_GROUP`) y `items count` por lista.
##
## HIPOTESIS (marcada en cada llamada, campo `verified`)
## ----------------------------------------------------
## 1. El margen se reparte como spread alrededor del valor: compra
##    `mv x (1 + j)` y venta `mv x (1 - j)` con `j` en [-m, +m]. Que
##    `trade profit margins` sea un rango esta medido; que sea el spread
##    comprador/vendedor, no.
## 2. El sorteo `j` es estable por id de item (hash FNV-1a), no por ciudad ni
##    por tienda: en Kenshi depende de la plaza (ver `ref.trade prices`), pero
##    el volcado no trae la tabla completa, asi que se usa una aproximacion
##    reproducible y se documenta.
## 3. La relacion de faccion mueve el precio +-15% en +-100 (`RELATION_MAX`).
##    No hay constante medida para esto.
## 4. Un item que no es `trade item` y se vende sin marca de botin pierde
##    `margins/2` (10%): el esquema no dice cual es el spread del mercader.
## 5. Los cortes de nivel de botin (1-250 / 251-1000 / >1000) los elige el
##    carril; los pools salen de los datos (`loot_tiers` en el JSON).
## 6. `profitability` + `ingredients` deberia dar el valor (esquema FCS), pero
##    NO lo reproduce (Steel bars: value 100, ingredient_value 1.200). Se usa
##    `base_value` y el calculo queda expuesto como dato, no como precio.
##
## El precio NO es de balance: cada factor sale de arriba o esta en `UNVERIFIED`.
## Regla del proyecto: si un numero no esta medido, se marca.

const DATA_PATH := "res://data/economy.json"

## Tope de la relacion de faccion: hipotesis (ver cabecera, punto 3).
const RELATION_MAX := 0.15

## Lo que no esta medido y viaja en cada precio.
const UNVERIFIED := [
	"spread compra/venta = trade_profit_margins repartido (el rango esta medido, el reparto no)",
	"jitter estable por id de item; en Kenshi depende de la plaza (ref.trade prices)",
	"relacion de faccion +-15% a +-100 (sin constante medida)",
	"item no-trade sin botin: -margins/2 (spread del mercader asumido)",
	"cortes de nivel de botin 250 / 1000 elegidos por el carril",
	"trade price mult se aplica a los bienes de comercio (sin confirmar)",
]

static var _cache := {}


# --- Carga e indices --------------------------------------------------------
static func data(path: String = DATA_PATH) -> Dictionary:
	if _cache.is_empty() or _cache.get("path", "") != path:
		_cache = _load(path)
	return _cache


static func _load(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("Economy: no se pudo abrir " + path)
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		push_error("Economy: JSON invalido en " + path)
		return {}

	var out: Dictionary = parsed
	out["path"] = path

	var items := {}
	for entry in out.get("items", []):
		if entry is Dictionary and entry.has("id"):
			items[String(entry["id"])] = entry
	out["item_index"] = items

	var vendors := {}
	for entry in out.get("vendors", []):
		if entry is Dictionary and entry.has("id"):
			vendors[String(entry["id"])] = entry
	out["vendor_index"] = vendors

	var shops := {}
	for entry in out.get("shops", []):
		if entry is Dictionary and entry.has("id"):
			shops[String(entry["id"])] = entry
	out["shop_index"] = shops

	var towns := {}
	for entry in out.get("town_trade_prices", []):
		if entry is Dictionary and entry.has("id"):
			var table := {}
			for price in entry.get("trade_prices", []):
				table[String(price.get("item", ""))] = float(price.get("pct", 100))
			var copy: Dictionary = entry.duplicate(true)
			copy["table"] = table
			towns[String(entry["id"])] = copy
	out["town_index"] = towns

	out["loot_pools"] = _build_loot_pools(out)
	return out


## Pool de botin por nivel: items de los grupos medidos dentro de la banda de
## valor del nivel. Se agrega el peso (chance) por id para que sea estable.
static func _build_loot_pools(data_in: Dictionary) -> Dictionary:
	var items: Dictionary = data_in.get("item_index", {})
	var tiers: Array = data_in.get("loot_tiers", [])
	var pools := {}
	for tier in tiers:
		if not (tier is Dictionary):
			continue
		var tier_id := String(tier.get("id", ""))
		var lo := float(tier.get("min_value", 1))
		var hi := float(tier.get("max_value", 0))
		var weights := {}
		for group in data_in.get("loot_groups", []):
			for product in group.get("products", []):
				var kind := String(product.get("kind", ""))
				if kind != "item" and kind != "weapon" and kind != "armour" and kind != "container":
					continue
				var item_id := String(product.get("id", ""))
				if not items.has(item_id):
					continue
				var value := float(items[item_id].get("base_value", 0))
				if value < lo or value > hi:
					continue
				var chance := int(product.get("chance", 0))
				weights[item_id] = int(weights.get(item_id, 0)) + (chance if chance > 0 else 1)
		pools[tier_id] = weights
	return pools


# --- Consultas --------------------------------------------------------------
static func items() -> Array:
	return data().get("items", [])


static func item_by_id(item_id: String) -> Dictionary:
	var idx: Dictionary = data().get("item_index", {})
	return idx.get(item_id, {})


static func vendor_by_id(vendor_id: String) -> Dictionary:
	var idx: Dictionary = data().get("vendor_index", {})
	return idx.get(vendor_id, {})


static func shop_by_id(shop_id: String) -> Dictionary:
	var idx: Dictionary = data().get("shop_index", {})
	return idx.get(shop_id, {})


static func constants() -> Dictionary:
	return data().get("constants", {})


## Multiplicador que paga una tienda al comprarte (`SQUAD_TEMPLATE.buy mult`).
## Medido: policia 0.25, gremio de ladrones 0.5; desconocida -> 1.0.
static func shop_buy_mult(shop_id: String) -> float:
	var shop := shop_by_id(shop_id)
	if shop.is_empty():
		return 1.0
	return float(shop.get("buy_mult", 1.0))


## Porcentaje de precio local de un item en un pueblo (`TOWN.ref.trade prices`).
## 100 = sin cambio. Medido, pero solo hay 7 pueblos con tabla.
static func town_price_pct(item_id: String, town_id: String) -> float:
	var towns: Dictionary = data().get("town_index", {})
	if not towns.has(town_id):
		return 100.0
	var table: Dictionary = towns[town_id].get("table", {})
	return float(table.get(item_id, 100.0))


## Productos de una lista de vendedores, con el item resuelto. Vacio si no
## existe la lista (no se inventan productos).
static func vendor_items(vendor_id: String) -> Array:
	var vendor := vendor_by_id(vendor_id)
	if vendor.is_empty():
		return []
	var out: Array = []
	for product in vendor.get("products", []):
		var row: Dictionary = product.duplicate()
		var item := item_by_id(String(row.get("id", "")))
		row["name"] = item.get("name", "")
		row["base_value"] = item.get("base_value", 0)
		row["category"] = item.get("category", "")
		row["trade_item"] = item.get("trade_item", false)
		row["resolved"] = not item.is_empty()
		out.append(row)
	return out


# --- Precio -----------------------------------------------------------------
## Precio de un item. Devuelve `{}` si el id no existe.
##
##   price("steel_bars")                  -> compra/venta a relacion 0
##   price("steel_bars", -100.0, false)   -> venta a una faccion enemiga
##   price("bread", 0.0, true, {"town_id": "stone_camp"})
##   price("hashish", 0.0, false, {"loot": true})
##
## `consts` admite: `town_id`, `loot` (bool), `crafted` (bool),
## `buy_mult` (lo que paga la tienda), `trade_profit_margins`,
## `global_price_mult`, `trade_price_mult` y `category_mult` (Dictionary).
static func price(item_id: String, faction_relation := 0.0, buy := true,
		consts := {}) -> Dictionary:
	var item := item_by_id(item_id)
	if item.is_empty():
		push_warning("Economy.price: item desconocido " + item_id)
		return {}

	var c := _constants_for(consts)
	var value := float(item.get("base_value", 0))
	var cat_mult := _category_mult(item, c)

	var market := value * cat_mult * float(c.get("global_price_mult", 1.0))
	var is_trade := bool(item.get("trade_item", false))
	if is_trade:
		market *= float(c.get("trade_price_mult", 1.0))

	var town_pct := 100.0
	if consts.has("town_id"):
		town_pct = town_price_pct(item_id, String(consts["town_id"]))
	market *= town_pct / 100.0

	var margins := float(c.get("trade_profit_margins", 0.0))
	var jitter := _jitter(item_id) * margins

	var rel := clampf(float(faction_relation), -100.0, 100.0) / 100.0
	var rel_buy := 1.0 - RELATION_MAX * rel
	var rel_sell := 1.0 + RELATION_MAX * rel

	var buy_raw := market * (1.0 + jitter) * rel_buy
	var sell_factor := _sell_factor(item, c, consts)
	var vendor_pay := float(consts.get("buy_mult", 1.0))
	var sell_raw := market * (1.0 - jitter) * sell_factor * rel_sell * vendor_pay

	var buy_price := 0
	var sell_price := 0
	if value > 0.0:
		buy_price = maxi(1, int(round(buy_raw)))
		sell_price = clampi(int(round(sell_raw)), 0, buy_price)

	return {
		"id": item_id,
		"price": buy_price if buy else sell_price,
		"buy": buy_price,
		"sell": sell_price,
		"value": int(round(value)),
		"market": snappedf(market, 0.01),
		"is_trade_item": is_trade,
		"town_pct": town_pct,
		"multipliers": {
			"category": cat_mult,
			"global": float(c.get("global_price_mult", 1.0)),
			"trade": float(c.get("trade_price_mult", 1.0)) if is_trade else 1.0,
			"jitter": snappedf(jitter, 0.0001),
			"relation_buy": rel_buy,
			"relation_sell": rel_sell,
			"sell_factor": sell_factor,
			"vendor_pay": vendor_pay,
		},
		"verified": {
			"value": true,
			"category_mult": true,
			"global_mult": true,
			"trade_mult": is_trade,
			"town_pct": consts.has("town_id"),
			"jitter": false,
			"relation": false,
			"spread": false,
			"sell_factor": is_trade or bool(consts.get("loot", false)),
			"vendor_pay": float(consts.get("buy_mult", 1.0)) != 1.0,
		},
		"unverified": UNVERIFIED,
	}


static func _constants_for(consts: Dictionary) -> Dictionary:
	var c := constants().duplicate(true)
	for key in ["trade_profit_margins", "global_price_mult", "trade_price_mult"]:
		if consts.has(key):
			c[key] = consts[key]
	var cat_override = consts.get("category_mult", {})
	if cat_override is Dictionary:
		var cats: Dictionary = c.get("categories", {}).duplicate()
		for key in cat_override:
			cats[key] = cat_override[key]
		c["categories"] = cats
	return c


## Multiplicador de categoria. `food price mult` solo toca `food crop` (lo dice
## el esquema); armas, armaduras, ropa y planos usan su constante de `type_27`.
static func _category_mult(item: Dictionary, c: Dictionary) -> float:
	var categories: Dictionary = c.get("categories", {})
	var kind := String(item.get("kind", ""))
	var category := String(item.get("category", ""))
	var mult := 1.0
	if bool(item.get("food_crop", false)):
		mult *= float(c.get("food_price_mult", 1.0))
	if kind == "weapon":
		mult *= float(categories.get("weapon", 1.0))
	elif kind == "armour":
		mult *= float(categories.get(category, categories.get("armour", 1.0)))
	elif int(item.get("function") if item.get("function") != null else -1) == 11:
		mult *= float(categories.get("blueprint", 1.0))
	return mult


## Cuanto del valor recibe el jugador al vender.
static func _sell_factor(item: Dictionary, c: Dictionary, consts: Dictionary) -> float:
	var kind := String(item.get("kind", ""))
	if bool(consts.get("loot", false)):
		if bool(consts.get("crafted", false)):
			if kind == "weapon":
				return float(c.get("loot_price_mult_player_weapons", 0.5))
			if kind == "armour":
				return float(c.get("loot_price_mult_player_armour", 1.0))
		if kind == "weapon" or kind == "armour":
			return float(c.get("loot_price_mult_gear", 0.15))
		return float(c.get("loot_price_mult", 0.15))
	if bool(item.get("trade_item", false)):
		return 1.0
	return 1.0 - float(c.get("trade_profit_margins", 0.0)) * 0.5


## j en [-1, 1): hash estable del id, sin depender del RNG del motor.
static func _jitter(item_id: String) -> float:
	var h := 2166136261
	for i in item_id.length():
		h = (h ^ item_id.unicode_at(i)) & 0xFFFFFFFF
		h = (h * 16777619) & 0xFFFFFFFF
	return float(h % 20001) / 10000.0 - 1.0


# --- Botin ------------------------------------------------------------------
## Botin reproducible: mismo `seed` y mismo `tier` dan la misma lista.
## `tier` es "low" | "mid" | "high" (bandas de `loot_tiers`); otro valor -> [].
static func loot_for(tier: String, seed: int) -> Array:
	var pools: Dictionary = data().get("loot_pools", {})
	if not pools.has(tier):
		push_warning("Economy.loot_for: nivel desconocido " + tier)
		return []
	var weights: Dictionary = pools[tier]
	if weights.is_empty():
		return []

	var ids: Array = weights.keys()
	ids.sort()
	var rng := _Rng.new(seed ^ hash(tier))

	var count := 1 + rng.next_int(2)  # 1..3 tipos
	count = mini(count, ids.size())
	var picked := {}
	var out: Array = []
	while out.size() < count:
		var total := 0
		for item_id in ids:
			if not picked.has(item_id):
				total += int(weights[item_id])
		if total <= 0:
			break
		var target := rng.next_int(total)
		var acc := 0
		var chosen := ""
		for item_id in ids:
			if picked.has(item_id):
				continue
			acc += int(weights[item_id])
			if target < acc:
				chosen = item_id
				break
		if chosen == "":
			break
		picked[chosen] = true
		var item := item_by_id(chosen)
		var p := price(chosen, 0.0, true, {"loot": false})
		out.append({
			"item_id": chosen,
			"name": item.get("name", ""),
			"qty": 1 + rng.next_int(3),
			"value": item.get("base_value", 0),
			"unit_price": p.get("buy", 0),
		})
	return out


# --- RNG determinista (mulberry32) -----------------------------------------
class _Rng:
	var state: int

	func _init(seed_value: int) -> void:
		state = seed_value & 0xFFFFFFFF
		if state == 0:
			state = 0x6D2B79F5

	func next_u32() -> int:
		state = (state + 0x6D2B79F5) & 0xFFFFFFFF
		var t := state
		t = ((t ^ (t >> 15)) * (t | 1)) & 0xFFFFFFFF
		t = (t ^ (t + (((t ^ (t >> 7)) * (t | 61)) & 0xFFFFFFFF))) & 0xFFFFFFFF
		return (t ^ (t >> 14)) & 0xFFFFFFFF

	func next_float() -> float:
		return float(next_u32()) / 4294967296.0

	## Entero en [0, n).
	func next_int(n: int) -> int:
		if n <= 1:
			return 0
		return int(next_float() * float(n))
