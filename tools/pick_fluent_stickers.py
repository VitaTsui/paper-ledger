import sys, json
sp=sys.argv[1]
meta=json.load(open(f'{sp}/meta.json'))
tree=[l.strip() for l in open(f'{sp}/tree.txt')]
by_lower={k.lower():k for k in meta}
by_cldr={v.get('cldr','').lower():k for k,v in meta.items()}
groups = [
 ("心情", "grinning face|beaming face with smiling eyes|face with tears of joy|smiling face with hearts|smiling face with heart-eyes|star-struck|face blowing a kiss|smiling face with halo|partying face|smiling face with sunglasses|nerd face|thinking face|shushing face|face with hand over mouth|zany face|money-mouth face|hugging face|sleeping face|sleepy face|drooling face|face savoring food|melting face|pleading face|loudly crying face|crying face|pouting face|face with steam from nose|exploding head|face screaming in fear|face with spiral eyes|woozy face|cold face|hot face|upside-down face|winking face|smirking face|relieved face|face with rolling eyes|grimacing face|yawning face|saluting face|face holding back tears|smiling cat with heart-eyes|grinning cat|ghost|alien|robot|pile of poo"),
 ("动物", "dog face|cat face|mouse face|hamster|rabbit face|fox|bear|panda|koala|tiger face|lion|cow face|pig face|frog|monkey face|chicken|penguin|bird|baby chick|hatching chick|duck|owl|unicorn|honeybee|butterfly|lady beetle|snail|turtle|octopus|tropical fish|dolphin|spouting whale|sloth|otter|hedgehog|sauropod|t-rex|swan|flamingo|peacock|paw prints"),
 ("植物", "cherry blossom|tulip|rose|sunflower|hibiscus|blossom|bouquet|white flower|seedling|four leaf clover|herb|potted plant|cactus|palm tree|evergreen tree|deciduous tree|maple leaf|fallen leaf|leaf fluttering in wind|mushroom|sheaf of rice|lotus|hyacinth"),
 ("天气", "sun|sun with face|sun behind cloud|cloud|cloud with rain|umbrella with rain drops|rainbow|snowflake|snowman|snowman without snow|high voltage|crescent moon|full moon face|new moon face|star|glowing star|shooting star|sparkles|comet|droplet|fire|cloud with lightning and rain|tornado|fog|water wave|ringed planet|milky way"),
 ("吃喝", "hot beverage|bubble tea|cup with straw|teacup without handle|beer mug|clinking glasses|wine glass|tropical drink|cocktail glass|beverage box|glass of milk|shortcake|birthday cake|cupcake|doughnut|cookie|chocolate bar|candy|lollipop|custard|ice cream|soft ice cream|shaved ice|pie|steaming bowl|spaghetti|sushi|bento box|rice ball|cooked rice|curry rice|dumpling|fried shrimp|oden|dango|fortune cookie|hamburger|pizza|french fries|hot dog|taco|sandwich|poultry leg|cut of meat|bacon|cooking|pancakes|waffle|bread|croissant|strawberry|watermelon|peach|cherries|grapes|banana|red apple|lemon|tangerine|pineapple|avocado|cheese wedge|popcorn|takeout box|fork and knife with plate"),
 ("节日", "christmas tree|wrapped gift|party popper|confetti ball|balloon|jack-o-lantern|red envelope|firecracker|fireworks|sparkler|moon viewing ceremony|carp streamer|wind chime|ribbon|trophy|1st place medal|crown|gem stone|ring|love letter|kiss mark|heart with ribbon|sparkling heart|ticket|admission tickets|tanabata tree|santa claus|mrs. claus|lantern? red paper lantern|bell"),
 ("生活", "house|house with garden|shopping bags|shopping cart|money bag|coin|yen banknote|dollar banknote|credit card|receipt|money with wings|chart increasing|airplane|high-speed train|bus|automobile|bicycle|kick scooter|ship|rocket|luggage|camera|camera with flash|mobile phone|laptop|headphone|video game|teddy bear|lipstick|dress|t-shirt|handbag|high-heeled shoe|sunglasses|bed|couch and lamp|bathtub|key|magic wand|crystal ball|mirror|puzzle piece|game die|pill|soap|basket|broom"),
 ("文具", "books|open book|notebook|notebook with decorative cover|memo|pencil|crayon|paintbrush|artist palette|scissors|pushpin|round pushpin|paperclip|straight ruler|triangular ruler|calendar|spiral calendar|tear-off calendar|alarm clock|hourglass done|light bulb|candle|envelope|scroll|label|bookmark|page with curl|card index|clipboard|fountain pen|black nib|writing hand|package|bookmark tabs"),
 ("符号", "red heart|orange heart|yellow heart|green heart|blue heart|purple heart|pink heart|brown heart|white heart|two hearts|revolving hearts|growing heart|heart exclamation|heart decoration|check mark button|cross mark|red exclamation mark|red question mark|hundred points|musical note|musical notes|speech balloon|thought balloon|anger symbol|dizzy|collision|sweat droplets|zzz"),
]
out=[]; missing=[]
for title, names in groups:
    items=[]
    for n in names.split('|'):
        n=n.split('? ')[-1].strip()
        key=by_lower.get(n.lower()) or by_cldr.get(n.lower())
        if not key: missing.append(n); continue
        cands=[p for p in tree if p.startswith(f'assets/{key}/') and p.endswith('.svg') and '/Flat/' in p]
        pref=[p for p in cands if '/Default/' in p] or [p for p in cands if '/Default/' not in p and 'skin' not in p.lower()] or cands
        if not pref: missing.append(n+' (no flat)'); continue
        path=pref[0]
        slug=path.rsplit('/',1)[1][:-4].replace('_flat_default','').replace('_flat','')
        items.append({"slug":slug,"path":path,"glyph":meta[key].get('glyph','')})
    out.append({"title":title,"items":items})
json.dump(out, open(f'{sp}/picked.json','w'), ensure_ascii=False, indent=0)
print('missing:', missing)
print({g['title']:len(g['items']) for g in out}, sum(len(g['items']) for g in out))
