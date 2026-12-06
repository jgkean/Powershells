# Flow C — Stamp All Company from table

Paste-ready apply notes for the already-saved **Unnamed** helper in folder **MRT Holidays All Company blast**. Empty-first save is already done. Apply cards only on that saved flow. Leave **OFF**. Never auto-on.

This agent did **not** open the designer, `cursor-ide-browser`, or any Workflows tab. Do not run `flowC-builder.js` while Flow B’s designer is the active builder.

## Target

| Item | Value |
|---|---|
| Name | **Stamp All Company from table** |
| Type | Manual Helper |
| State | **OFF** (do not toggle) |
| Folder | MRT Holidays All Company blast `01M2KV5NG0HPJY42MFTF80ZPAC` (group_id 183529, org 1185) |
| floId | **Likely 471443** — confirm from the builder after open (`b._id` in the script status). Do not `GET /app/api/flo/471443` from a browser this script does not own. |
| Calls | Flow B **Stamp table holidays for one user** floId **471444** |
| Graph | GET All Company members `3ca53ebf-89de-4060-9557-e32443e2b7e1` |
| Connection | **MRT Holiday Calendar** via `setConfig(171697)` on the Raw Request (same as Flow B) |

Frozen (do not open): live MRT Holiday Calendar flows 471432 / 471424 / 471430. Frozen while the other agent works: Flow B designer `52e85eb4-cd29-4f39-b281-57f064335ef7` / floId 471444.

## How to find the Unnamed builder UUID

Open the **Unnamed** helper from the blast folder **after Flow B is saved and that designer tab is closed or unused**. Then in `Runtime.evaluate`:

```javascript
(function () {
  var st = window.store.getState();
  return Object.keys(st.builders || {}).map(function (id) {
    var w = st.builders[id];
    var b = w && w.builder;
    return {
      builderUuid: id,
      name: b && b._name,
      floId: b && b._id,
      methods: b && b._methods && b._methods.length,
      dirty: w && w.dirty
    };
  });
})()
```

Pick the row that is **not** `new`, **not** floId `471444` / `471446`, **not** named Stamp table holidays / Stamp one holiday row.

- Title in the toolbar is `.MuiTypography-h5` (often still **Unnamed**).
- Expected: `floId` **471443**, `methods` **1** (Helper Flow only), `name` Unnamed.
- `flowC-builder.js` discovers this itself and **refuses** Flow A/B/live builders. You do not have to hard-code the UUID unless discovery returns more than one safe hit.

## Pagination (one For Each only)

A flow may have only **one** For Each. Two For Each cards fail `INVALID_SINK`. Recursion is **For Each + Call Flow**, not a second loop.

1. Optional helper input `next_url`.
2. If `next_url` is empty, GET  
   `https://graph.microsoft.com/v1.0/groups/3ca53ebf-89de-4060-9557-e32443e2b7e1/members?$select=id,mail,userPrincipalName&$top=999`
3. If `next_url` is set, GET that URL as-is (Graph `@odata.nextLink`, including `$skiptoken`). Do not append `$select` again.
4. Parse body → Object Get `value` → **one** For Each (Ignore Errors) → Flow B `471444`.
5. Object Get `@odata.nextLink`. After the For Each, Continue If that link is not empty → **Call Flow C** with `next_url` = the link (same flo, usually `b._id` / 471443).

Ineligible All Company people stop inside Flow B. They do not get events.

## Card sequence

Existing card 0 is Helper Flow (`root:kernel:control:0.0.1:callable`). Add only these. **No** `root:kernel:control:0.0.1:if` (If/Else flopacks fail import / are not used here).

| # | Card | Address | Inputs / mapping |
|---|---|---|---|
| 0 | Helper Flow (existing) | `root:kernel:control:0.0.1:callable` | Add string input **`next_url`**. No `upn`. |
| 1 | Compose `firstUrl` | `root:kernel:string:0.0.1:compose` | `_text_` = first Graph members URL above. No chips. |
| 2 | Assign If `urlPick` | `root:kernel:control:0.0.1:assignIf` | `operator` = `is not empty`. `left-operand` ← helper `next_url`. `valueIfTrue` ← helper `next_url`. `valueIfFalse` ← Compose `output`. |
| 3 | Raw Request `membersGet` | `root:channels:http:httpfunctions:1.0.24:raw` | `Method` = `GET`. `URL` ← Assign If `output`. `Query` / `Headers` / `Body` empty. **`setConfig(171697)`**. |
| 4 | Parse `membersParse` | `root:kernel:json:0.0.1:parse` | `string` ← Raw Request `Body`. |
| 5 | Object Get `getValue` | `root:kernel:object:0.0.1:get` | `path` = `value`. `object` ← Parse `output`. |
| 6 | Object Get `getNext` | `root:kernel:object:0.0.1:get` | `path` = `@odata.nextLink`. `object` ← Parse `output`. |
| 7 | For Each - Ignore Errors | `root:kernel:list:0.0.1:asyncEach` | `list` ← `getValue` `output` (Graph `value` array). `flo` = `{id:471444}`. `concurrency` = `1`. **One of these only.** |
| 8 | Continue If `cifNext` | `root:kernel:control:0.0.1:continueIf` | `operator` = `is not empty`. `left-operand` ← `getNext` `output`. `message` = `no more Graph pages`. |
| 9 | Call Flow `callSelf` | **see below** | `flo` = `{id: <this flo, likely 471443>}`. Map **`next_url`** ← `getNext` `output`. After For Each, not a second For Each. |

### For Each → Flow B mapping

After `flo` is `{id:471444}`, the designer hydrates Flow B’s helper inputs onto the For Each card (same pattern as Flow B → Flow A `{id:471446}`).

| Flow B input | Source |
|---|---|
| `upn` | Item **`mail`**, fallback **`userPrincipalName`** |
| `allow_temp` | Static **`false`** (string). Script sets this when the input appears. |

Ignore Errors is the `asyncEach` card (exported name **For Each - Ignore Errors**). Do not also add `each`.

If `upn` does not hydrate as a script-writable input, drag in the designer after save:

1. Item `mail` → `upn`
2. If the mapping UI allows Assign If / coalesce, `mail` empty → `userPrincipalName`
3. People with neither fail Flow B’s empty-`upn` Continue If and get no events

### Call Flow address

No exported Call Flow card exists in the local flopacks (Identify Inactive and holiday packs have For Each + nested callable, not a standalone Call Flow). The builder **probes** catalog + these addresses and keeps the first card whose metadata name looks like Call Flow:

- `root:kernel:control:0.0.1:call`
- `root:kernel:control:0.0.1:callFlo`
- `root:kernel:control:0.0.1:callFlow`
- `root:kernel:flos:0.0.1:call`
- `root:kernel:flow:0.0.1:call`
- `root:kernel:flows:0.0.1:call`

If none construct, status returns `callFlow.added: false` and `callCandidates`. Parent adds **Flows → Call Flow** after the Continue If, chooses this same helper, maps `next_url` ← `@odata.nextLink`. That is still one For Each.

Dump catalog without adding cards:

```javascript
(function () {
  var chs = window.store.getState().channels || {};
  var hits = [];
  Object.keys(chs).forEach(function (ch) {
    var vers = chs[ch].versions || {};
    Object.keys(vers).forEach(function (vk) {
      var methods = (vers[vk] && vers[vk].methods) || {};
      Object.keys(methods).forEach(function (mk) {
        var m = methods[mk];
        var name = (m.name || (m.metadata && m.metadata.name) || mk || "").toString();
        if (/call/i.test(name) || /call/i.test(mk)) {
          hits.push({ ch: ch, ver: vk, key: mk, name: name });
        }
      });
    });
  });
  return hits;
})()
```

Kernel address form: `root:kernel:<ch>:<ver>:<key>`. HTTP form: `root:channels:http:<ch>:<ver>:<key>`.

## Pipe / ordering spine

```
Helper --next_url--> Assign If (left + valueIfTrue)
Compose firstUrl --output--> Assign If (valueIfFalse)
Assign If --output--> Raw Request URL
Raw Request --Body--> Parse
Parse --output--> Get value
Parse --output--> Get nextLink
Get value --output--> For Each list
Get nextLink --output--> Continue If left-operand
For Each --> Continue If --> Call Flow
Get nextLink --output--> Call Flow next_url
```

`addPipe` creates data edges (same as the Flow B eligibility inject). `addOrdering` is also set on the For Each → Continue If → Call Flow spine so page N finishes before the recursive page.

## Constructor pattern (matches Flow B eligibility inject)

```javascript
var Ctor = b._methods[0].constructor;
function add(addr) {
  return new Promise(function (res, rej) {
    new Ctor(b, addr, function (err, m) {
      if (err) rej(err instanceof Error ? err : new Error(JSON.stringify(err)));
      else res(m);
    });
  });
}
m.setConfig(171697);           // Raw Request only
m.setInput(id, { type, collection: false, data, defaultValue: data, error: false });
src.addPipe(dest, destInputId, srcOutputId, null);
helper.addPipe(dest, destInputId, helperOutputOrInputId, null);
helper.setInput({ key: "next_url", type: "string", collection: false, data: "", defaultValue: "", error: false });
fe.setInput(floInputId, { type: "flo", collection: false, data: { id: 471444 }, defaultValue: { id: 471444 }, error: false });
b.save(...)
```

Do not inject on `/flows/new`. Do not add a second For Each. Do not grant Graph permissions (GroupMember.Read.All is already done).

## Apply

1. Flow B done and its designer not the active builder.
2. Open Unnamed in the blast folder.
3. Confirm builder dump: floId 471443 (or the leftover Unnamed), methods === 1.
4. Paste `flowC-builder.js` into `Runtime.evaluate` (`awaitPromise: true`).
5. Read the status object. Confirm `stillOff`, `forEach.flo === 471444`, `connection` 171697, at most one `asyncEach`.
6. If `upnMapped` is false, drag Item `mail` → `upn` (fallback `userPrincipalName`).
7. If `callFlow.added` is false, add Call Flow from the picker as above.
8. Save from the toolbar if `saved` is false. **Do not Run** All Company. **Do not turn ON.**

## Unknown without the designer

- Exact Unnamed **builder UUID** (new each time that canvas opens).
- Exact `b._id` if 471443 was remapped (status reports it).
- Whether For Each hydrates `upn` / `allow_temp` as script-writable inputs after `{id:471444}`, or only as designer mapping UI.
- Call Flow catalog key / address (not in local exports).
- Whether Object Get `value` types as a collection; if For Each `list` rejects it, the pipe needs a designer confirm.
- Whether `assignIf` uses `valueIfTrue` / `valueIfFalse` on this org (Flow A inject used those keys; script dumps keys if they differ).

## Files

- `holidays/okta-workflows/flowC-apply.md` (this file)
- `holidays/okta-workflows/flowC-builder.js` (IIFE)
