.pragma library

// Evaluate the small formula language used by the sheets editor. All cell
// references share one evaluation context so cycles and repeated references
// are handled consistently across nested formulas.

function formulaError(code) {
    throw { sheetFormulaError: code };
}

function numberValue(value) {
    if (typeof value !== "number" || !isFinite(value))
        formulaError("#ERR");
    return value;
}

function columnNumber(letters) {
    var result = 0;
    for (var i = 0; i < letters.length; ++i)
        result = result * 26 + letters.charCodeAt(i) - 64;
    return result;
}

function columnLetters(number) {
    var result = "";
    while (number > 0) {
        var remainder = (number - 1) % 26;
        result = String.fromCharCode(65 + remainder) + result;
        number = Math.floor((number - 1) / 26);
    }
    return result;
}

function cellCoordinates(id) {
    var match = /^([A-Z]+)([1-9][0-9]*)$/.exec(id);
    if (!match)
        formulaError("#ERR");
    var row = Number(match[2]);
    var column = columnNumber(match[1]);
    if (!isFinite(row) || !isFinite(column) || row < 1 || column < 1)
        formulaError("#ERR");
    return { column: column, row: row };
}

function tokenize(source) {
    var tokens = [];
    var position = 0;

    while (position < source.length) {
        var rest = source.slice(position);
        var match = /^\s+/.exec(rest);
        if (match) {
            position += match[0].length;
            continue;
        }

        match = /^(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?/.exec(rest);
        if (match) {
            var number = Number(match[0]);
            if (!isFinite(number))
                formulaError("#ERR");
            tokens.push({ type: "number", value: number });
            position += match[0].length;
            continue;
        }

        match = /^[A-Za-z]+[0-9]+(?![A-Za-z0-9_])/.exec(rest);
        if (match) {
            tokens.push({ type: "cell", value: match[0].toUpperCase() });
            position += match[0].length;
            continue;
        }

        match = /^[A-Za-z_][A-Za-z0-9_]*/.exec(rest);
        if (match) {
            tokens.push({ type: "identifier", value: match[0].toUpperCase() });
            position += match[0].length;
            continue;
        }

        var character = rest.charAt(0);
        if ("+-*/():,".indexOf(character) !== -1) {
            tokens.push({ type: character });
            ++position;
            continue;
        }

        formulaError("#ERR");
    }

    return tokens;
}

function evaluateCell(id, context) {
    id = id.toUpperCase();
    cellCoordinates(id);

    if (Object.prototype.hasOwnProperty.call(context.cache, id))
        return context.cache[id];
    if (context.visiting[id])
        formulaError("#CYCLE");

    context.visiting[id] = true;
    try {
        var hasCell = context.cells !== null
                && context.cells !== undefined
                && Object.prototype.hasOwnProperty.call(context.cells, id);
        var value = evaluateRaw(hasCell ? context.cells[id] : "", context);
        context.cache[id] = value;
        return value;
    } finally {
        delete context.visiting[id];
    }
}

function expandRange(range, context) {
    var first = cellCoordinates(range.first);
    var last = cellCoordinates(range.last);
    var firstColumn = Math.min(first.column, last.column);
    var lastColumn = Math.max(first.column, last.column);
    var firstRow = Math.min(first.row, last.row);
    var lastRow = Math.max(first.row, last.row);
    var values = [];

    for (var column = firstColumn; column <= lastColumn; ++column) {
        for (var row = firstRow; row <= lastRow; ++row)
            values.push(evaluateCell(columnLetters(column) + row, context));
    }
    return values;
}

function applyFunction(name, args, context) {
    if (name !== "SUM" && name !== "AVERAGE" && name !== "MIN" && name !== "MAX")
        formulaError("#ERR");

    var values = [];
    for (var i = 0; i < args.length; ++i) {
        if (args[i] && args[i].sheetRange)
            values = values.concat(expandRange(args[i], context));
        else
            values.push(numberValue(args[i]));
    }

    if (name === "SUM") {
        var sum = 0;
        for (var j = 0; j < values.length; ++j)
            sum += numberValue(values[j]);
        return numberValue(sum);
    }

    if (!values.length)
        formulaError("#ERR");

    var result = numberValue(values[0]);
    for (var k = 1; k < values.length; ++k) {
        var value = numberValue(values[k]);
        if (name === "AVERAGE")
            result += value;
        else if (name === "MIN")
            result = Math.min(result, value);
        else
            result = Math.max(result, value);
    }

    return numberValue(name === "AVERAGE" ? result / values.length : result);
}

function FormulaParser(source, context) {
    this.tokens = tokenize(source);
    this.context = context;
    this.position = 0;
}

FormulaParser.prototype.current = function(type) {
    var token = this.tokens[this.position];
    if (!token || (type && token.type !== type))
        return null;
    return token;
};

FormulaParser.prototype.take = function(type) {
    var token = this.current(type);
    if (token)
        ++this.position;
    return token;
};

FormulaParser.prototype.expect = function(type) {
    var token = this.take(type);
    if (!token)
        formulaError("#ERR");
    return token;
};

FormulaParser.prototype.parse = function() {
    if (!this.tokens.length)
        formulaError("#ERR");
    var value = this.parseExpression();
    if (this.position !== this.tokens.length || (value && value.sheetRange))
        formulaError("#ERR");
    return numberValue(value);
};

FormulaParser.prototype.parseExpression = function() {
    var value = this.parseTerm();
    while (this.current("+") || this.current("-")) {
        var addition = this.take("+") !== null;
        if (!addition)
            this.expect("-");
        var right = this.parseTerm();
        value = numberValue(addition
                            ? numberValue(value) + numberValue(right)
                            : numberValue(value) - numberValue(right));
    }
    return value;
};

FormulaParser.prototype.parseTerm = function() {
    var value = this.parseUnary();
    while (this.current("*") || this.current("/")) {
        var multiply = this.take("*") !== null;
        if (!multiply)
            this.expect("/");
        var right = numberValue(this.parseUnary());
        if (!multiply && right === 0)
            formulaError("#ERR");
        value = numberValue(multiply ? numberValue(value) * right
                                     : numberValue(value) / right);
    }
    return value;
};

FormulaParser.prototype.parseUnary = function() {
    if (this.take("+"))
        return numberValue(this.parseUnary());
    if (this.take("-"))
        return numberValue(-numberValue(this.parseUnary()));
    return this.parsePrimary();
};

FormulaParser.prototype.parsePrimary = function() {
    var token = this.take("number");
    if (token)
        return token.value;

    token = this.take("cell");
    if (token) {
        if (this.take(":")) {
            var end = this.expect("cell");
            return { sheetRange: true, first: token.value, last: end.value };
        }
        return evaluateCell(token.value, this.context);
    }

    token = this.take("identifier");
    if (token) {
        this.expect("(");
        var args = [];
        if (!this.current(")")) {
            do {
                args.push(this.parseExpression());
            } while (this.take(","));
        }
        this.expect(")");
        return applyFunction(token.value, args, this.context);
    }

    if (this.take("(")) {
        var value = this.parseExpression();
        this.expect(")");
        return value;
    }

    formulaError("#ERR");
};

function evaluateRaw(raw, context) {
    if (raw === null || raw === undefined)
        return 0;

    var source = String(raw).trim();
    if (!source.length)
        return 0;
    if (source.charAt(0) === "=")
        source = source.slice(1).trim();

    return new FormulaParser(source, context).parse();
}

function evaluate(cells, expr) {
    var context = {
        cells: cells || {},
        visiting: Object.create(null),
        cache: Object.create(null)
    };

    try {
        return evaluateRaw(expr, context);
    } catch (error) {
        if (error && (error.sheetFormulaError === "#CYCLE"
                      || error.sheetFormulaError === "#ERR"))
            return error.sheetFormulaError;
        return "#ERR";
    }
}
