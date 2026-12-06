(async function () {
  var FIRST_URL =
    "https://graph.microsoft.com/v1.0/groups/00000000-0000-0000-0000-000000000012/members?$select=id,mail,userPrincipalName&$top=999";
  var FLOW_B_ID = 471444;
  var FLOW_A_ID = 471446;
  var FLOW_C_HINT = 471443;
  var CONN = 171697;
  var LIVE_IDS = { 471432: 1, 471424: 1, 471430: 1 };
  var FORBIDDEN_BUILDERS = {
    "52e85eb4-cd29-4f39-b281-57f064335ef7": "Flow B designer"
  };
  var FORBIDDEN_NAMES = [
    "stamp table holidays for one user",
    "stamp one holiday row",
    "on office 365 assigned",
    "stamp remaining holidays",
    "stamp remaining basel"
  ];

  function errStr(e) {
    if (!e) return null;
    return e.message || e.stack || (typeof e === "string" ? e : JSON.stringify(e));
  }

  function st() {
    return window.store.getState();
  }

  function listBuilders() {
    var builders = st().builders || {};
    return Object.keys(builders).map(function (k) {
      var w = builders[k];
      var b = w && w.builder;
      return {
        k: k,
        name: b && (b._name || b.name),
        id: b && b._id,
        n: b && b._methods && b._methods.length,
        dirty: w && w.dirty
      };
    });
  }

  function isForbiddenName(name) {
    var n = String(name || "").toLowerCase();
    if (!n) return false;
    if (n === "unnamed" || n === "stamp all company from table") return false;
    return FORBIDDEN_NAMES.some(function (p) {
      return n.indexOf(p) >= 0;
    });
  }

  function pickWrap() {
    var builders = st().builders || {};
    var rows = listBuilders();
    var safe = [];
    rows.forEach(function (r) {
      if (r.k === "new" || !builders[r.k] || !builders[r.k].builder) return;
      if (FORBIDDEN_BUILDERS[r.k]) return;
      if (r.id === FLOW_B_ID || r.id === FLOW_A_ID || LIVE_IDS[r.id]) return;
      if (isForbiddenName(r.name)) return;
      safe.push(r);
    });
    var hit =
      safe.find(function (r) {
        return r.id === FLOW_C_HINT;
      }) ||
      safe.find(function (r) {
        return String(r.name || "").toLowerCase() === "stamp all company from table";
      }) ||
      safe.find(function (r) {
        return String(r.name || "").toLowerCase() === "unnamed" && r.n === 1;
      }) ||
      safe.find(function (r) {
        return String(r.name || "").toLowerCase() === "unnamed";
      });
    if (!hit && safe.length === 1) hit = safe[0];
    return {
      wrap: hit ? builders[hit.k] : null,
      builderUuid: hit && hit.k,
      rows: rows,
      safe: safe
    };
  }

  function inId(m, key) {
    var hit = Object.values((m._node._model.inputs && m._node._model.inputs.data) || {}).find(function (i) {
      return i.key === key;
    });
    return hit && hit.id;
  }

  function outId(m, key) {
    var hit = Object.values((m._node._model.outputs && m._node._model.outputs.data) || {}).find(function (o) {
      return o.key === key;
    });
    return hit && hit.id;
  }

  function inputKeys(m) {
    return Object.values((m._node._model.inputs && m._node._model.inputs.data) || {}).map(function (i) {
      return i.id + ":" + i.key + ":" + i.type;
    });
  }

  function setVal(m, id, type, data) {
    if (!id) return "missing-id";
    var e = m.setInput(id, { type: type, collection: false, data: data, defaultValue: data, error: false });
    return e && e.message ? e.message : null;
  }

  function setFlo(m, id, flo) {
    if (!id) return "missing-flo-id";
    var e = m.setInput(id, { type: "flo", collection: false, data: flo, defaultValue: flo, error: false });
    return e && e.message ? e.message : null;
  }

  function helperOut(helper, key) {
    var o = outId(helper, key);
    if (o) return o;
    return inId(helper, key);
  }

  function scanCallAddrs() {
    var hardcoded = [
      "root:kernel:control:0.0.1:call",
      "root:kernel:control:0.0.1:callFlo",
      "root:kernel:control:0.0.1:callFlow",
      "root:kernel:flos:0.0.1:call",
      "root:kernel:flow:0.0.1:call",
      "root:kernel:flows:0.0.1:call"
    ];
    var seen = {};
    var out = [];
    function push(addr) {
      if (!addr || seen[addr]) return;
      seen[addr] = 1;
      out.push(addr);
    }
    hardcoded.forEach(push);
    var chs = st().channels || {};
    Object.keys(chs).forEach(function (ch) {
      var vers = chs[ch].versions || {};
      Object.keys(vers).forEach(function (vk) {
        var methods = (vers[vk] && vers[vk].methods) || {};
        Object.keys(methods).forEach(function (mk) {
          var m = methods[mk];
          var name = (m.name || (m.metadata && m.metadata.name) || mk || "").toString();
          if (!/call\s*flow|callflow|callflo/i.test(name) && !/^call$/i.test(mk)) return;
          if (/http|channel/i.test(String(chs[ch].type || "")) || chs[ch].http) {
            push("root:channels:http:" + ch + ":" + vk + ":" + mk);
          }
          push("root:kernel:" + ch + ":" + vk + ":" + mk);
          push("root:channels:http:" + ch + ":" + vk + ":" + mk);
        });
      });
    });
    return out;
  }

  function looksLikeCallFlow(m, addr) {
    var meta = (m._node._model && m._node._model.metadata) || {};
    var name = meta.name || (m._node.data && m._node.data.name) || "";
    var key = (m._node._model && m._node._model.key) || (m._node && m._node.key) || "";
    if (/call\s*flow/i.test(name)) return true;
    if (/callFlo|callFlow/i.test(key)) return true;
    if (/:call$/i.test(addr) && inId(m, "flo")) return true;
    return false;
  }

  function saveBuilder(b) {
    return new Promise(function (resolve) {
      var done = false;
      function fin(err, id) {
        if (done) return;
        done = true;
        resolve({ err: errStr(err), id: id });
      }
      try {
        var r = b.save(function (err, id) {
          fin(err, id);
        });
        if (r && typeof r.then === "function") {
          r.then(
            function (id) {
              fin(null, id);
            },
            function (e) {
              fin(e);
            }
          );
        }
      } catch (e) {
        fin(e);
      }
      setTimeout(function () {
        if (!done) fin("save-timeout");
      }, 20000);
    });
  }

  var picked = pickWrap();
  if (!picked.wrap) {
    return {
      ok: false,
      refused: true,
      refuseReason: "No safe Unnamed / Flow C builder. Do not run this on Flow A, Flow B, or live Org Holiday Calendar flows.",
      builders: picked.rows,
      safe: picked.safe,
      stillOff: true,
      browser: false
    };
  }

  var wrap = picked.wrap;
  var b = wrap.builder;
  var helper = b._methods[0];
  var notes = [];
  var status = {
    ok: false,
    saved: false,
    builderUuid: picked.builderUuid,
    floId: b._id,
    name: b._name,
    nMethodsBefore: b._methods.length,
    stillOff: true,
    browser: false
  };

  if (FORBIDDEN_BUILDERS[picked.builderUuid]) {
    return {
      ok: false,
      refused: true,
      refuseReason: FORBIDDEN_BUILDERS[picked.builderUuid],
      builderUuid: picked.builderUuid,
      stillOff: true
    };
  }
  if (!b._id) {
    return { ok: false, refused: true, refuseReason: "Builder has no flo id; empty-first save is not done.", stillOff: true };
  }
  if (b._id === FLOW_B_ID || b._id === FLOW_A_ID || LIVE_IDS[b._id]) {
    return { ok: false, refused: true, refuseReason: "floId " + b._id + " is not Flow C.", floId: b._id, stillOff: true };
  }
  if (isForbiddenName(b._name)) {
    return { ok: false, refused: true, refuseReason: "Name looks like A/B/live: " + b._name, stillOff: true };
  }

  var alreadyEach = b._methods.filter(function (m) {
    return (m._node && m._node.key === "asyncEach") || (m._node._model && m._node._model.key === "asyncEach");
  });
  if (alreadyEach.length) {
    return {
      ok: true,
      alreadyApplied: true,
      refused: false,
      builderUuid: picked.builderUuid,
      floId: b._id,
      name: b._name,
      nMethods: b._methods.length,
      asyncEachCount: alreadyEach.length,
      stillOff: true,
      notes: ["Cards already present. Not adding a second For Each."]
    };
  }

  var Ctor = helper.constructor;
  function add(addr) {
    return new Promise(function (res, rej) {
      new Ctor(b, addr, function (err, m) {
        if (err) rej(err instanceof Error ? err : new Error(JSON.stringify(err)));
        else res(m);
      });
    });
  }

  try {
    if (typeof b.name === "function") b.name("Stamp All Company from table");
    else b._name = "Stamp All Company from table";
    var desc =
      "Manual All Company blast. Empty next_url = first Graph members page. For Each Flow B 471444 allow_temp=false Ignore Errors. Recurse on @odata.nextLink via Call Flow. Leave OFF. Never auto-on.";
    try {
      if (typeof b.description === "function") b.description(desc);
      else b.description = desc;
    } catch (e) {
      notes.push("desc=" + errStr(e));
    }

    var nextIn = inId(helper, "next_url");
    if (!nextIn) {
      var addIn = helper.setInput({
        key: "next_url",
        type: "string",
        collection: false,
        data: "",
        defaultValue: "",
        error: false
      });
      notes.push("add next_url=" + ((addIn && addIn.id) || (addIn && addIn.message) || "ok"));
      nextIn = inId(helper, "next_url");
    }
    status.nextUrlInputId = nextIn;

    var firstUrl = await add("root:kernel:string:0.0.1:compose");
    var urlPick = await add("root:kernel:control:0.0.1:assignIf");
    var membersGet = await add("root:channels:http:httpfunctions:1.0.24:raw");
    var membersParse = await add("root:kernel:json:0.0.1:parse");
    var getValue = await add("root:kernel:object:0.0.1:get");
    var getNext = await add("root:kernel:object:0.0.1:get");
    var fe = await add("root:kernel:list:0.0.1:asyncEach");
    var cifNext = await add("root:kernel:control:0.0.1:continueIf");

    notes.push("assignIfKeys=" + inputKeys(urlPick).join(","));
    notes.push("rawKeys=" + inputKeys(membersGet).join(","));
    notes.push("feKeys=" + inputKeys(fe).join(","));

    setVal(firstUrl, inId(firstUrl, "_text_"), "string", FIRST_URL);

    setVal(urlPick, inId(urlPick, "operator"), "string", "is not empty");
    if (nextIn) {
      helper.addPipe(urlPick, inId(urlPick, "left-operand"), helperOut(helper, "next_url"), null);
      var vt = inId(urlPick, "valueIfTrue") || inId(urlPick, "trueValue") || inId(urlPick, "value");
      if (vt) helper.addPipe(urlPick, vt, helperOut(helper, "next_url"), null);
    }
    var vf = inId(urlPick, "valueIfFalse") || inId(urlPick, "falseValue");
    if (vf) firstUrl.addPipe(urlPick, vf, outId(firstUrl, "output"), null);
    else notes.push("assignIf missing valueIfFalse");

    try {
      membersGet.setConfig(CONN);
      notes.push("cfgGet=ok");
    } catch (e) {
      notes.push("cfgGet=" + errStr(e));
    }
    setVal(membersGet, inId(membersGet, "Method"), "string", "GET");
    urlPick.addPipe(membersGet, inId(membersGet, "URL"), outId(urlPick, "output"), null);

    membersGet.addPipe(membersParse, inId(membersParse, "string"), outId(membersGet, "Body"), null);

    setVal(getValue, inId(getValue, "path"), "string", "value");
    membersParse.addPipe(getValue, inId(getValue, "object"), outId(membersParse, "output"), null);

    setVal(getNext, inId(getNext, "path"), "string", "@odata.nextLink");
    membersParse.addPipe(getNext, inId(getNext, "object"), outId(membersParse, "output"), null);

    getValue.addPipe(fe, inId(fe, "list"), outId(getValue, "output"), null);
    notes.push("floSet=" + setFlo(fe, inId(fe, "flo"), { id: FLOW_B_ID }));
    if (inId(fe, "concurrency")) setVal(fe, inId(fe, "concurrency"), "number", 1);

    var allowTempSet = false;
    var upnMapped = false;
    function tryMapFe(card) {
      if (!card) return;
      var at = inId(card, "allow_temp");
      if (at) {
        setVal(card, at, "string", "false");
        allowTempSet = true;
      }
      if (inId(card, "upn")) notes.push("upnInputOn=" + (card._uuid || "fe"));
    }
    tryMapFe(fe);
    try {
      var floInp = fe.getInput && inId(fe, "flo") ? fe.getInput(inId(fe, "flo")) : null;
      var floData = floInp && (floInp.defaultValue || (floInp.value && floInp.value.data));
      var methods = floData && floData.methods;
      if (methods && methods.forEach) {
        methods.forEach(function (raw) {
          var live = b._methods.find(function (x) {
            return x._uuid === raw.uuid;
          });
          tryMapFe(live);
        });
      }
    } catch (e) {
      notes.push("floWalk=" + errStr(e));
    }

    setVal(cifNext, inId(cifNext, "operator"), "string", "is not empty");
    setVal(cifNext, inId(cifNext, "message"), "string", "no more Graph pages");
    getNext.addPipe(cifNext, inId(cifNext, "left-operand"), outId(getNext, "output"), null);

    var callSelf = null;
    var callAddr = null;
    var callTried = [];
    var addrs = scanCallAddrs();
    for (var i = 0; i < addrs.length; i++) {
      try {
        var cand = await add(addrs[i]);
        if (looksLikeCallFlow(cand, addrs[i])) {
          callSelf = cand;
          callAddr = addrs[i];
          callTried.push({ addr: addrs[i], ok: true, name: (cand._node.data && cand._node.data.name) || addrs[i] });
          break;
        }
        if (typeof b.removeMethod === "function") b.removeMethod(cand);
        callTried.push({
          addr: addrs[i],
          ok: true,
          removed: true,
          name: (cand._node.data && cand._node.data.name) || ""
        });
      } catch (e) {
        callTried.push({ addr: addrs[i], err: errStr(e) });
      }
    }

    var selfFlo = { id: b._id || FLOW_C_HINT };
    if (callSelf) {
      notes.push("callFloSet=" + setFlo(callSelf, inId(callSelf, "flo") || inId(callSelf, "flow"), selfFlo));
      var callNext = inId(callSelf, "next_url");
      if (callNext) getNext.addPipe(callSelf, callNext, outId(getNext, "output"), null);
      else notes.push("callFlow next_url input not hydrated; map in designer");
    }

    try {
      if (typeof b.addOrdering === "function") {
        b.addOrdering([helper, firstUrl]);
        b.addOrdering([firstUrl, urlPick]);
        b.addOrdering([urlPick, membersGet]);
        b.addOrdering([membersGet, membersParse]);
        b.addOrdering([membersParse, getValue]);
        b.addOrdering([membersParse, getNext]);
        b.addOrdering([getValue, fe]);
        b.addOrdering([fe, cifNext]);
        if (callSelf) b.addOrdering([cifNext, callSelf]);
      }
    } catch (e) {
      notes.push("order=" + errStr(e));
    }

    wrap.dirty = true;
    var saveRes = await saveBuilder(b);

    var eachCount = b._methods.filter(function (m) {
      return (m._node && m._node.key === "asyncEach") || (m._node._model && m._node._model.key === "asyncEach");
    }).length;

    status.ok = !saveRes.err && eachCount === 1;
    status.saved = !saveRes.err;
    status.saveErr = saveRes.err;
    status.saveId = saveRes.id;
    status.name = b._name;
    status.floId = b._id;
    status.nMethods = b._methods.length;
    status.asyncEachCount = eachCount;
    status.ids = {
      firstUrl: firstUrl._uuid,
      urlPick: urlPick._uuid,
      membersGet: membersGet._uuid,
      membersParse: membersParse._uuid,
      getValue: getValue._uuid,
      getNext: getNext._uuid,
      forEach: fe._uuid,
      cifNext: cifNext._uuid,
      callSelf: callSelf && callSelf._uuid
    };
    status.connection = { membersGet: CONN };
    status.forEach = {
      flo: FLOW_B_ID,
      concurrency: 1,
      ignoreErrors: true,
      allowTempSet: allowTempSet,
      upnMapped: upnMapped,
      keysAfter: inputKeys(fe)
    };
    status.callFlow = {
      added: !!callSelf,
      address: callAddr,
      floId: selfFlo.id,
      tried: callTried
    };
    status.notes = notes;
    status.stillOff = true;
    return status;
  } catch (e) {
    status.ok = false;
    status.fail = errStr(e);
    status.nMethods = b._methods.length;
    status.notes = notes;
    status.stillOff = true;
    return status;
  }
})();
