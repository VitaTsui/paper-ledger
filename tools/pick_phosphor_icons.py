import sys, json
allnames=set(l.strip() for l in open(sys.argv[1]))
groups = [
 ("餐饮", "bowl-food bowl-steam fork-knife hamburger pizza cake cookie bread egg egg-crack carrot avocado orange-slice apple-logo pepper fish fish-simple shrimp cooking-pot popcorn ice-cream grains cheese hamburger"),
 ("饮品", "coffee coffee-bean beer-stein beer-bottle wine martini brandy champagne pint-glass jar drop"),
 ("出行", "bus train train-simple subway taxi car car-simple motorcycle bicycle scooter gas-pump charging-station airplane-tilt airplane-takeoff boat sailboat rocket suitcase suitcase-rolling map-trifold map-pin compass road-horizon ticket parking"),
 ("购物", "shopping-bag shopping-bag-open shopping-cart storefront basket tag t-shirt dress pants hoodie sneaker high-heel boot handbag backpack eyeglasses sunglasses watch diamond sparkle scissors hair-dryer package receipt"),
 ("居家", "house house-line buildings key lightbulb lamp drop flame wifi-high plug television armchair couch bed bathtub shower toilet toilet-paper broom washing-machine oven fan thermometer umbrella plant flower-tulip tree"),
 ("数码", "device-mobile laptop desktop monitor keyboard mouse headphones speaker-hifi camera video-camera game-controller watch printer sim-card cloud"),
 ("娱乐", "film-slate film-strip popcorn music-notes microphone-stage guitar piano-keys headphones confetti mask-happy ticket puzzle-piece dice-five cards club palette paint-brush camera tent mountains island beach-ball swimming-pool"),
 ("运动健康", "barbell basketball soccer-ball tennis-ball volleyball baseball football person-simple-run person-simple-bike person-simple-swim pill first-aid first-aid-kit heartbeat stethoscope syringe tooth bandaids hospital"),
 ("学习工作", "book-open book books notebook notepad pencil-simple pen-nib graduation-cap student exam briefcase calendar clock alarm newspaper certificate chalkboard-teacher translate laptop presentation-chart"),
 ("人情", "gift heart hand-heart handshake envelope-simple envelope-open users users-three baby person flower-lotus confetti cake champagne crown ring-hand"),
 ("宠物", "cat dog paw-print bird fish-simple rabbit horse cow butterfly bone"),
 ("金融", "money money-wavy wallet coins coin hand-coins piggy-bank bank credit-card currency-cny currency-circle-dollar chart-line-up chart-pie-slice trend-up trend-down receipt vault scales calculator invoice"),
 ("其他", "tag star heart-straight smiley sparkle lightning leaf sun moon cloud-rain snowflake globe-hemisphere-east question dots-three-circle package"),
]
out=[]; missing=[]; seen=set()
for title, names in groups:
    items=[]
    for n in names.split():
        if n not in allnames: missing.append(n); continue
        if n in seen: continue
        seen.add(n); items.append(n)
    out.append([title, items])
json.dump(out, open(sys.argv[2],'w'), ensure_ascii=False)
print('missing', missing); print({t:len(i) for t,i in out}, len(seen))
