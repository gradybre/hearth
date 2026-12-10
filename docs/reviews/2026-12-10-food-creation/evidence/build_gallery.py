from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import json,html
root=Path(__file__).resolve().parent.parent
m=json.loads((root/'mockups/manifest.json').read_text())
fontpath=root.parents[2]/'assets/fonts/SourceSans3.ttf'
f=ImageFont.truetype(str(fontpath),22)
small=ImageFont.truetype(str(fontpath),17)
selected=['s06','s08','s10','s19']
byid={s['id']:s for s in m['screens']}
def board(ids,name,title,width=330):
 images=[]
 for id in ids:
  im=Image.open(root/byid[id]['file']).convert('RGB'); im=im.resize((width,round(im.height*width/im.width)))
  images.append((id,im))
 cols=len(ids) if len(ids)<=4 else 3
 gap=24; top=100
 w=cols*width+(cols+1)*gap
 rows=(len(ids)+cols-1)//cols
 heights=[max(im.height for _,im in images[r*cols:(r+1)*cols])+58 for r in range(rows)]
 h=top+sum(heights)+gap*rows+38
 out=Image.new('RGB',(w,h),'#F0DEC9');d=ImageDraw.Draw(out)
 d.text((gap,20),title,font=f,fill='#2A211A');d.text((gap,52),'PROPOSAL / Illustrative nutrition / Full scrolling screens',font=small,fill='#574538')
 y=top
 for r in range(rows):
  for col,(id,im) in enumerate(images[r*cols:(r+1)*cols]):
   x=gap+col*(width+gap);d.text((x,y),id.upper()+': '+byid[id]['name'].split(': ',1)[-1],font=small,fill='#2A211A')
   out.paste(im,(x,y+35))
  y+=heights[r]+gap
 out.save(root/'mockups'/name)
board(selected,'overview.png','Hearth: A simpler path from food to log')
board(['s19','s23','s22','s06'],'metadata-overview.png','Hearth: Context with a clear hierarchy')
for n in range(0,len(m['screens']),4):
 ids=[s['id'] for s in m['screens'][n:n+4]]
 board(ids,f'board-{n//4+1:02}.png','Hearth: Creation review',width=290)
fontcss=(root/'hearth-creation-preview.html').read_text().split('<style>')[1].split('\n#hearth-review')[0]
changes=[('Make Save helpful','Bring required fixes into view; confirm package proposals in one place.'),('Create without leaving the meal','Scan, read a label or enter manually, then return to the original portion review.'),('Separate home and restaurants','Scope every picker and match; log single menu foods without creating a recipe.'),('Lead with a familiar portion','Label serving, can, pot or piece first. Keep 100 g as an honest reference when needed.'),('Make conversions reviewable','Enter label/package equivalences once. Keep approximate and drained/prepared facts visible.'),('Simplify recipes and preferences','Essentials first; explain matches; separate remembered wording from preferred products.')]
rows=''.join('<tr><th>'+a+'</th><td>'+b+'</td></tr>' for a,b in changes)
shots=''.join('<figure id="'+s['id']+'"><a href="'+s['file']+'"><img loading="lazy" src="'+s['file']+'" alt="'+html.escape(s['name'])+' proposed screen"></a><figcaption><b>'+s['id'].upper()+'</b> '+html.escape(s['name'])+'</figcaption></figure>' for s in m['screens'])
extras=''.join('<figure><a href="mockups/'+file+'"><img loading="lazy" src="mockups/'+file+'" alt="'+label+'"></a><figcaption>'+label+'</figcaption></figure>' for file,label in [('desktop-recipe-editor.png','Desktop recipe editor'),('dark-food-editor.png','Dark food editor'),('small-large-text-food-editor.png','Narrow form with enlarged text')])
current=''.join('<figure><a href="current/'+file+'"><img loading="lazy" src="current/'+file+'" alt="'+label+' current screen"></a><figcaption>'+label+', current Flutter UI</figcaption></figure>' for file,label in [('ingredient-resolution-phone-manual.png','Food editor'),('probe-save-no-visible-explanation.png','Save with hidden package requirement'),('probe-mixed-ingredient-picker.png','Mixed home and restaurant picker'),('ingredient-resolution-phone-review.png','Ingredient review')])
page='''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>Hearth — food and recipe creation review</title><style>'''+fontcss+'''
*{box-sizing:border-box}body{margin:0;background:#FAF1E5;color:#2A211A;font:18px/1.5 HearthSans,sans-serif}main{max-width:1280px;margin:auto;padding:50px 28px}h1,h2{font-family:HearthSerif,Georgia,serif;line-height:1.13;font-weight:600}h1{font-size:48px;max-width:800px;margin:10px 0 20px}h2{font-size:30px;margin-top:55px}p{max-width:820px}a{color:#933D0E}nav{display:flex;flex-wrap:wrap;gap:16px;margin:24px 0}nav a{padding:10px 16px;border:1px solid #83715A;border-radius:8px;text-decoration:none;font-weight:600}nav a:first-child{background:#933D0E;color:#FBF5EA;border-color:#933D0E}.kicker{font-size:14px;text-transform:uppercase;letter-spacing:1px;color:#574538}table{width:100%;border-collapse:collapse;font-size:18px}th,td{text-align:left;vertical-align:top;padding:15px 12px;border-bottom:1px solid #DFCDB2}th{width:32%;font-weight:600}.overview{max-width:100%;height:auto;display:block;border-radius:10px}.gallery{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:25px;align-items:start}figure{margin:0;min-width:0}figure a{display:block}figure img{width:100%;height:430px;object-fit:cover;object-position:top;border:1px solid #DFCDB2;border-radius:12px;background:#FCF5EA}figcaption{font-size:16px;margin:10px 0 18px}figcaption b{color:#933D0E;margin-right:5px}.muted{color:#574538}.extras{grid-template-columns:2fr 1fr 1fr}footer{margin-top:50px;border-top:1px solid #DFCDB2;padding:20px 0;font-size:16px}@media(max-width:800px){.gallery,.extras{grid-template-columns:repeat(2,minmax(0,1fr))}h1{font-size:36px}}@media(max-width:450px){main{padding:28px 18px}.gallery,.extras{grid-template-columns:1fr}figure img{height:500px}th,td{display:block;width:100%;padding:8px 0}td{padding-bottom:18px}h1{font-size:32px}}
</style></head><body><main><p class="kicker">Hearth / Product review / 10 December 2026</p><h1>Food and recipe creation,<br>with a clearer next step.</h1><p>A task-first proposal for logging, creating foods, making recipes and ordering at restaurants. Based on the current code and rendered Flutter flows. <b>No application changes have been made.</b></p><nav><a href="REVIEW_AND_PLAN.md">Read the full review & plan</a><a href="hearth-creation-preview.html">Explore the screen preview</a><a href="#screens">All screenshots</a><a href="evidence/VALIDATION.md">Review evidence</a></nav><table>'''+rows+'''</table><h2>Context with a clear hierarchy</h2><p class="muted">Identity above the title. Date and meal in one labeled group. Calories beside their portion. Small status badges and unboxed list details replace strings of separators.</p><a href="mockups/metadata-overview.png"><img class="overview" src="mockups/metadata-overview.png" alt="Restaurant, food detail, recipe library and food editor using structured metadata"></a><h2>Four key moments</h2><p class="muted">The focused food editor, an actionable save error, the return to logging, and a restaurant-only bowl builder.</p><a href="mockups/overview.png"><img class="overview" src="mockups/overview.png" alt="Four proposed screens: food editor, validation, portion review and restaurant bowl"></a><h2 id="screens">Every proposed screen</h2><p class="muted">Click a thumbnail for the complete PNG. Thumbnails crop the long scrolling content; individual PNGs do not. All nutrition is illustrative, including restaurant figures. The preview supports representative interactions, not real food or log writes.</p><div class="gallery">'''+shots+'''</div><h2>Responsive and appearance variants</h2><div class="gallery extras">'''+extras+'''</div><h2>Current screens behind the findings</h2><p class="muted">These captures use the real Flutter widgets with synthetic data at baseline 95a2a6e. They are evidence of the reviewed build, not mockups.</p><div class="gallery">'''+current+'''</div><footer>18 findings; 5 implementation milestones; 191 existing targeted tests passed; 3 diagnostic probes reproduced the defects.<br>Physical-device, camera, screen-reader and real-label checks remain part of implementation acceptance.</footer></main></body></html>'''
(root/'index.html').write_text(page)
print('Gallery written:',len(m['screens']),'screens plus 3 responsive variants')
