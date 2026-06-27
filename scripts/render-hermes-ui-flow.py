from PIL import Image, ImageDraw, ImageFont, ImageFilter
from pathlib import Path
import textwrap

OUT = Path('/Users/Kosta/LocalDev/osaurus/docs/hermes-integration/ui-images')
OUT.mkdir(parents=True, exist_ok=True)

W, H = 1600, 1050
BG = (10, 14, 24)
PANEL = (24, 31, 48)
PANEL2 = (31, 41, 62)
STROKE = (70, 92, 125)
TEXT = (242, 247, 255)
MUTED = (155, 170, 196)
CYAN = (74, 214, 255)
GREEN = (82, 220, 146)
YELLOW = (255, 202, 89)
RED = (255, 104, 120)
BLUE = (125, 162, 255)
PURPLE = (184, 135, 255)
BLACK = (0,0,0)

font_paths = [
    '/System/Library/Fonts/Supplemental/Arial.ttf',
    '/System/Library/Fonts/Supplemental/Helvetica.ttf',
    '/Library/Fonts/Arial.ttf',
]

def font(size, bold=False):
    candidates = []
    if bold:
        candidates += ['/System/Library/Fonts/Supplemental/Arial Bold.ttf', '/Library/Fonts/Arial Bold.ttf']
    candidates += font_paths
    for p in candidates:
        try:
            return ImageFont.truetype(p, size)
        except Exception:
            pass
    return ImageFont.load_default()

F = {k: font(v[0], v[1]) for k, v in {
    'title': (42, True), 'h1': (32, True), 'h2': (24, True), 'body': (21, False),
    'small': (17, False), 'smallb': (17, True), 'tiny': (14, True), 'code': (18, False)
}.items()}

def canvas(title, subtitle):
    im = Image.new('RGB', (W, H), BG)
    # subtle gradient
    pix = im.load()
    for y in range(H):
        for x in range(W):
            a = x/W*0.35 + y/H*0.35
            pix[x,y] = (int(BG[0]+25*a), int(BG[1]+35*a), int(BG[2]+55*a))
    d = ImageDraw.Draw(im)
    d.text((60, 46), title, font=F['title'], fill=TEXT)
    d.text((62, 98), subtitle, font=F['body'], fill=MUTED)
    return im, d

def rr(d, box, fill, outline=None, width=1, r=24):
    d.rounded_rectangle(box, radius=r, fill=fill, outline=outline, width=width)

def txt(d, xy, text, fill=TEXT, f='body', maxw=None, linegap=6):
    x,y = xy
    if maxw is None:
        d.text((x,y), text, font=F[f], fill=fill)
        return y + d.textbbox((x,y), text, font=F[f])[3] - y
    words = text.split()
    lines=[]; cur=''
    for w in words:
        cand = (cur+' '+w).strip()
        if d.textlength(cand, font=F[f]) <= maxw or not cur:
            cur = cand
        else:
            lines.append(cur); cur = w
    if cur: lines.append(cur)
    for line in lines:
        d.text((x,y), line, font=F[f], fill=fill)
        y += F[f].size + linegap
    return y

def pill(d, x, y, text, color, pad=12):
    tw = d.textlength(text, font=F['tiny'])
    box = (x, y, x+tw+pad*2, y+31)
    rr(d, box, tuple(int(c*0.20) for c in color), outline=tuple(min(255,int(c*0.75)) for c in color), r=15)
    d.text((x+pad, y+7), text, font=F['tiny'], fill=color)
    return box[2] + 8

def field(d, x, y, w, label, value, muted=False):
    d.text((x,y), label, font=F['smallb'], fill=MUTED)
    rr(d, (x, y+28, x+w, y+84), PANEL2, outline=(58,73,104), r=14)
    d.text((x+18, y+45), value, font=F['body'], fill=(190,200,216) if muted else TEXT)
    return y+102

def row(d, x, y, w, title, detail, badge=None, selected=False, color=CYAN):
    rr(d, (x,y,x+w,y+88), (29,42,62) if selected else (22,29,44), outline=color if selected else (48,60,82), width=2 if selected else 1, r=18)
    d.ellipse((x+22, y+28, x+44, y+50), fill=color if selected else (70,80,100))
    d.text((x+58,y+15), title, font=F['h2'], fill=TEXT)
    d.text((x+58,y+48), detail, font=F['small'], fill=MUTED)
    if badge:
        pill(d, x+w-190, y+26, badge, color)
    if selected:
        d.text((x+w-42,y+28), '✓', font=F['h2'], fill=GREEN)
    return y+102

def setup_image():
    im,d = canvas('Hermes setup flow', 'Provider preset, host-only config, optional API token, and discovery/test connection states.')
    rr(d, (60,150,1540,980), PANEL, outline=STROKE, r=32)
    # sidebar
    rr(d, (90,190,330,900), (18,24,38), outline=(42,54,78), r=24)
    for i,item in enumerate(['General','Models','Remote Providers','Tools','Approvals']):
        y=230+i*64
        if item=='Remote Providers': rr(d,(112,y-10,308,y+42),(31,79,101),outline=(60,190,220),r=14)
        d.text((130,y), item, font=F['body'], fill=TEXT if item=='Remote Providers' else MUTED)
    # provider list
    d.text((380,200), 'Remote Providers', font=F['h1'], fill=TEXT)
    d.text((382,240), 'Add Hermes as a first-class external agent runtime.', font=F['small'], fill=MUTED)
    y=290
    y=row(d,380,y,520,'Hermes Agent','Profiles, tools, approvals, runs','First-class',True,CYAN)
    y=row(d,380,y,520,'OpenAI-Compatible','Plain chat-completions endpoint','API',False,BLUE)
    y=row(d,380,y,520,'Ollama','Local model server, optional key','Local',False,GREEN)
    x=390
    for text,color in [('Preset: Hermes',CYAN),('Auth token optional',GREEN),('Health fallback /v1/health',BLUE)]: x=pill(d,x,620,text,color)
    # config sheet
    rr(d, (960,200,1490,895), (17,23,37), outline=(80,102,140), r=26)
    d.text((1000,235), 'Hermes Agent', font=F['h1'], fill=TEXT)
    txt(d,(1002,278),'Connect to the Hermes API server. Leave token blank for local servers without API_SERVER_KEY.',MUTED,'small',430)
    yy=350
    yy=field(d,1000,yy,430,'Provider name','Hermes Agent')
    yy=field(d,1000,yy,430,'Host','127.0.0.1:8080')
    yy=field(d,1000,yy,430,'API token','Optional / blank is allowed', True)
    rr(d,(1000,yy+5,1160,yy+58),CYAN,r=24); d.text((1024,yy+21),'Test Connection',font=F['smallb'],fill=BLACK)
    rr(d,(1175,yy+5,1295,yy+58),GREEN,r=24); d.text((1209,yy+21),'Save',font=F['smallb'],fill=BLACK)
    status_y=780
    for s,c in [('OK  GET /health, fallback /v1/health',GREEN),('OK  GET /models discovers Hermes profiles',GREEN),('OK  No Authorization header when token blank',YELLOW)]:
        d.text((1000,status_y),s,font=F['small'],fill=c); status_y+=34
    im.save(OUT/'hermes-setup-config.png')

def picker_image():
    im,d = canvas('Hermes profile selection flow', 'Hermes profiles appear in the unified model picker as external agent runtime rows.')
    rr(d,(60,150,1540,980),PANEL,outline=STROKE,r=32)
    rr(d,(90,190,365,905),(18,24,38),outline=(42,54,78),r=24)
    d.text((120,225),'Chats',font=F['h2'],fill=TEXT)
    for i,item in enumerate(['Hermes integration','Local model eval','Release notes']):
        y=285+i*74
        if i==0: rr(d,(112,y-12,338,y+48),(35,52,76),outline=(72,95,130),r=16)
        d.text((128,y),item,font=F['smallb' if i==0 else 'small'],fill=TEXT if i==0 else MUTED)
    rr(d,(400,190,1490,905),(15,21,34),outline=(54,68,98),r=28)
    d.text((445,230),'Choose Agent Runtime',font=F['h1'],fill=TEXT)
    d.text((447,272),'Unified picker: local models, Osaurus Router, and configured Hermes profiles.',font=F['small'],fill=MUTED)
    y=335
    y=row(d,445,y,980,'Hermes coding','Hermes profile • selected host owns tools, memory, sessions, approvals','Hermes Agent',True,CYAN)
    y=row(d,445,y,980,'Hermes gpt','Hermes profile • external runtime selection','Hermes Agent',False,CYAN)
    y=row(d,445,y,980,'Qwen3 30B Instruct','Local MLX model • no external agent tools','Local',False,GREEN)
    y=row(d,445,y,980,'OpenAI router / gpt-5.1','Router model • cloud runtime metadata','Router',False,BLUE)
    rr(d,(445,795,1425,865),(21,32,50),outline=(52,75,110),r=18)
    d.text((475,818),'Selected model id: hermes/coding',font=F['code'],fill=CYAN)
    d.text((475,848),'Display: Hermes profile / external runtime, not a generic remote model',font=F['small'],fill=MUTED)
    im.save(OUT/'hermes-profile-picker.png')

def run_image():
    im,d = canvas('Hermes run + tool-call flow', 'Streaming/tool-capable messages route through /v1/runs with progress, approvals, stop, and clean final text.')
    rr(d,(60,150,1540,980),PANEL,outline=STROKE,r=32)
    rr(d,(95,190,1045,900),(15,21,34),outline=(54,68,98),r=28)
    d.text((130,225),'Chat: Hermes coding',font=F['h1'],fill=TEXT)
    pill(d, 132, 270, 'Runtime: /v1/runs', CYAN); pill(d, 302,270,'Streaming SSE',BLUE); pill(d,435,270,'Tools enabled',GREEN)
    rr(d,(140,330,980,420),(30,39,56),r=20)
    txt(d,(170,355),'User: Check the repo status, explain what changed, and ask before committing anything risky.',TEXT,'body',760)
    rr(d,(140,455,980,735),(20,29,45),outline=(50,68,98),r=20)
    d.text((170,485),'Hermes stream events mapped into Osaurus UI',font=F['h2'],fill=TEXT)
    events=[('message.delta','Rendering visible answer tokens',CYAN),('reasoning.available','Reasoning hint shown without leaking protocol markers',PURPLE),('tool.started','Tool progress: terminal',BLUE),('tool.completed','Tool completed: terminal-1 • result summarized',GREEN),('approval.request','Approval card required before side effect',YELLOW),('run.completed','Final answer, sentinels filtered from text',GREEN)]
    yy=535
    for ev,desc,c in events:
        rr(d,(170,yy,950,yy+42),(28,39,58),outline=(52,69,96),r=12)
        d.text((190,yy+11),ev,font=F['smallb'],fill=c)
        d.text((365,yy+11),desc,font=F['small'],fill=MUTED)
        yy+=48
    rr(d,(140,770,980,850),(28,39,58),outline=(52,69,96),r=18)
    d.text((170,795),'Stop button → POST /v1/runs/{run_id}/stop',font=F['body'],fill=RED)
    d.text((170,825),'One-shot respondWithTools filters progress sentinels from final user-visible text.',font=F['small'],fill=MUTED)
    # approval card
    rr(d,(1090,250,1490,790),(18,24,38),outline=YELLOW,r=28)
    d.text((1130,288),'Approval Required',font=F['h1'],fill=YELLOW)
    txt(d,(1132,340),'Hermes requested a side-effecting tool call. Osaurus surfaces the exact action and risk summary before approval.',MUTED,'small',310)
    labels=[('Action','Send iMessage'),('Person','Kosta'),('Target chat','Hermes integration'),('Directory','/Users/Kosta/LocalDev/osaurus'),('Risk','External message + repo\ncontext')]
    yy=435
    for k,v in labels:
        d.text((1130,yy),k,font=F['tiny'],fill=MUTED)
        d.text((1235,yy),v,font=F['smallb'],fill=TEXT)
        yy+=50
    rr(d,(1130,700,1270,750),GREEN,r=22); d.text((1168,716),'Approve',font=F['smallb'],fill=BLACK)
    rr(d,(1290,700,1430,750),(55,62,80),r=22); d.text((1327,716),'Deny',font=F['smallb'],fill=TEXT)
    im.save(OUT/'hermes-run-tools-approval.png')

def inventory_image():
    im,d = canvas('Hermes capabilities, skills, and toolsets visibility', 'Read-only inventory surfaces what the selected Hermes host/profile exposes; Osaurus does not mutate live Hermes config.')
    rr(d,(60,150,1540,980),PANEL,outline=STROKE,r=32)
    cols=[(95,210,520,870,'Capabilities',CYAN), (585,210,1010,870,'Skills',PURPLE), (1075,210,1500,870,'Toolsets',GREEN)]
    for x1,y1,x2,y2,title,c in cols:
        rr(d,(x1,y1,x2,y2),(15,21,34),outline=(54,68,98),r=26)
        d.text((x1+30,y1+30),title,font=F['h1'],fill=TEXT)
        pill(d,x1+30,y1+78,'GET only',c)
    # capabilities
    items=[('Auth','Optional bearer token'),('Profiles','coding, gpt, default'),('Runs','/v1/runs streaming SSE'),('Approvals','approve / deny / stop controls'),('Tools','Exact args + progress mapping')]
    yy=335
    for k,v in items:
        d.text((125,yy),k,font=F['smallb'],fill=CYAN); txt(d,(240,yy),v,MUTED,'small',230); yy+=76
    # skills
    skills=[('super-auto-research','Research loop, findings, iteration logs'),('hermes-agent','Hermes docs/workflow helper'),('code-review','Reviewer lane behavior'),('release-notes','Summaries and final reports')]
    yy=335
    for name,desc in skills:
        rr(d,(615,yy,980,yy+74),(29,37,56),outline=(58,70,98),r=15)
        d.text((638,yy+14),name,font=F['smallb'],fill=PURPLE)
        txt(d,(638,yy+40),desc,MUTED,'small',310)
        yy+=88
    # toolsets
    toolsets=[('terminal','enabled • shell commands'),('file','enabled • repo reads/writes'),('browser','available • web UI/CDP'),('cronjob','visible • approval for mutation'),('messaging','approval for side effects')]
    yy=335
    for name,desc in toolsets:
        rr(d,(1105,yy,1470,yy+64),(29,37,56),outline=(58,70,98),r=15)
        d.text((1128,yy+14),name,font=F['smallb'],fill=GREEN)
        d.text((1245,yy+14),desc,font=F['small'],fill=MUTED)
        yy+=78
    rr(d,(110,895,1485,940),(21,32,50),outline=(52,75,110),r=18)
    d.text((140,908),'Safety boundary: read-only visibility is safe; live Hermes gateway/config/cron/launchd mutation still requires explicit approval.',font=F['body'],fill=YELLOW)
    im.save(OUT/'hermes-inventory-visibility.png')

setup_image(); picker_image(); run_image(); inventory_image()
print('\n'.join(str(p) for p in sorted(OUT.glob('hermes-*.png'))))
