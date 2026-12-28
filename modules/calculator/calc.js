.pragma library

function normalizeExpr(raw) {
    return String(raw || "")
        .replace(/×/g, "*")
        .replace(/÷/g, "/")
        .replace(/−/g, "-")
        .replace(/,/g, ".")
        .replace(/\s+/g, "");
}

function tokenize(expr) {
    var tokens = [];
    var i = 0;
    while (i < expr.length) {
        var ch = expr.charAt(i);
        if ((ch >= "0" && ch <= "9") || ch === ".") {
            var numStr = "";
            var dots = 0;
            while (i < expr.length && ((expr.charAt(i) >= "0" && expr.charAt(i) <= "9") || expr.charAt(i) === ".")) {
                if (expr.charAt(i) === ".") dots++;
                if (dots > 1) return { error: "Invalid number" };
                numStr += expr.charAt(i);
                i++;
            }
            if (numStr === ".") return { error: "Invalid number" };
            var val = parseFloat(numStr);
            if (!isFinite(val)) return { error: "Number too large" };
            tokens.push({ type: "num", value: val });
            continue;
        }
        if ("+-*/^%()".indexOf(ch) !== -1) {
            tokens.push({ type: "op", value: ch });
            i++;
            continue;
        }
        return { error: "Invalid character: " + ch };
    }
    return { tokens: tokens };
}

function evaluate(raw) {
    var expr = normalizeExpr(raw);
    if (expr === "") return { ok: false, empty: true, error: "" };

    var lex = tokenize(expr);
    if (lex.error) return { ok: false, empty: false, error: lex.error };

    var tokens = lex.tokens;
    var pos = 0;

    function peek() {
        return pos < tokens.length ? tokens[pos] : null;
    }

    function consume() {
        return tokens[pos++];
    }

    function parseExpression() {
        var left = parseTerm();
        if (left.error) return left;
        while (peek() && peek().type === "op" && (peek().value === "+" || peek().value === "-")) {
            var op = consume().value;
            var right = parseTerm();
            if (right.error) return right;
            left = { value: op === "+" ? left.value + right.value : left.value - right.value };
        }
        return left;
    }

    function parseTerm() {
        var left = parsePower();
        if (left.error) return left;
        while (peek() && peek().type === "op" && (peek().value === "*" || peek().value === "/")) {
            var op = consume().value;
            var right = parsePower();
            if (right.error) return right;
            if (op === "/") {
                if (right.value === 0) return { error: "Cannot divide by zero" };
                left = { value: left.value / right.value };
            } else {
                left = { value: left.value * right.value };
            }
        }
        return left;
    }

    function parsePower() {
        var left = parseUnary();
        if (left.error) return left;
        if (peek() && peek().type === "op" && peek().value === "^") {
            consume();
            var right = parsePower();
            if (right.error) return right;
            var res = Math.pow(left.value, right.value);
            if (!isFinite(res)) return { error: "Result out of range" };
            return { value: res };
        }
        return left;
    }

    function parseUnary() {
        if (peek() && peek().type === "op" && (peek().value === "+" || peek().value === "-")) {
            var op = consume().value;
            var inner = parseUnary();
            if (inner.error) return inner;
            return { value: op === "-" ? -inner.value : inner.value };
        }
        return parsePostfix();
    }

    function parsePostfix() {
        var base = parsePrimary();
        if (base.error) return base;
        while (peek() && peek().type === "op" && peek().value === "%") {
            consume();
            base = { value: base.value / 100 };
        }
        return base;
    }

    function parsePrimary() {
        var tok = peek();
        if (!tok) return { error: "Incomplete expression" };
        if (tok.type === "num") {
            consume();
            return { value: tok.value };
        }
        if (tok.type === "op" && tok.value === "(") {
            consume();
            var inner = parseExpression();
            if (inner.error) return inner;
            var close = peek();
            if (!close || close.type !== "op" || close.value !== ")") {
                return { error: "Missing closing )" };
            }
            consume();
            return inner;
        }
        return { error: "Unexpected token" };
    }

    var res = parseExpression();
    if (res.error) return { ok: false, empty: false, error: res.error };
    if (pos !== tokens.length) return { ok: false, empty: false, error: "Unexpected token" };
    if (!isFinite(res.value)) return { ok: false, empty: false, error: "Result out of range" };

    return { ok: true, value: cleanFloat(res.value), formatted: formatNumber(res.value) };
}

function cleanFloat(n) {
    if (Object.is(n, -0) || Math.abs(n) < 1e-14) return 0;
    var rounded = Math.round(n * 1e12) / 1e12;
    return Math.abs(rounded) < 1e-14 ? 0 : rounded;
}

function formatNumber(n) {
    var c = cleanFloat(n);
    if (!isFinite(c)) return "Error";
    if (c !== 0 && (Math.abs(c) >= 1e12 || Math.abs(c) < 1e-8)) {
        return c.toExponential(6).replace(/\.?0+e/, "e");
    }
    var s = String(c);
    if (s.indexOf("e") !== -1 || s.indexOf("E") !== -1) return s;
    var parts = s.split(".");
    var intPart = parts[0];
    var fracPart = parts.length > 1 ? parts[1] : "";
    var neg = intPart.charAt(0) === "-";
    if (neg) intPart = intPart.slice(1);
    var grouped = intPart.replace(/\B(?=(\d{3})+(?!\d))/g, ",");
    return (neg ? "-" : "") + grouped + (fracPart !== "" ? "." + fracPart : "");
}

function displayExpr(raw) {
    return String(raw || "")
        .replace(/\*/g, "×")
        .replace(/\//g, "÷")
        .replace(/-/g, "−");
}
