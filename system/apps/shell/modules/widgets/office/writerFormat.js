.pragma library

// TextEdit.getFormattedText() wraps a selection in a complete HTML document.
// Return only its marked fragment so inserting it does not duplicate the body.
function escapeHtml(value) {
    return String(value || "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;");
}

function isMultiline(plainText) {
    return /[\r\n\u2028\u2029]/.test(String(plainText || ""));
}

function lines(plainText) {
    return String(plainText || "").split(/[\r\n\u2028\u2029]+/);
}

function selectedFragment(html, plainText) {
    const source = String(html || "");
    const startMarker = "<!--StartFragment-->";
    const endMarker = "<!--EndFragment-->";
    const start = source.indexOf(startMarker);
    const end = source.lastIndexOf(endMarker);
    if (start >= 0 && end > start) {
        const fragment = source.slice(start + startMarker.length, end);
        if (!isMultiline(plainText) && fragment.length > 0)
            return fragment;
    }
    return escapeHtml(plainText);
}

function stripStyles(fragment, format) {
    return fragment.replace(/\s*style\s*=\s*(["'])(.*?)\1/gi, function(match, quote, style) {
        const declarations = [];
        const parts = style.split(";");
        for (let i = 0; i < parts.length; ++i) {
            const part = parts[i].trim();
            const colon = part.indexOf(":");
            if (colon < 1)
                continue;
            const name = part.slice(0, colon).trim().toLowerCase();
            const value = part.slice(colon + 1).trim();
            if (format === "bold" && name === "font-weight")
                continue;
            if (format === "italic" && name === "font-style")
                continue;
            if ((format === "underline" || format === "strike") && name === "text-decoration") {
                const unwanted = format === "underline" ? "underline" : "line-through";
                const kept = value.split(/\s+/).filter(function(entry) {
                    return entry.toLowerCase() !== unwanted;
                });
                if (kept.length > 0)
                    declarations.push(name + ": " + kept.join(" "));
                continue;
            }
            declarations.push(name + ": " + value);
        }
        return declarations.length > 0 ? " style=" + quote + declarations.join("; ") + ";" + quote : "";
    });
}

function stripInline(fragment, format) {
    let result = fragment;
    if (format === "bold")
        result = result.replace(/<\/?(?:b|strong)\b[^>]*>/gi, "");
    else if (format === "italic")
        result = result.replace(/<\/?(?:i|em)\b[^>]*>/gi, "");
    else if (format === "underline")
        result = result.replace(/<\/?u\b[^>]*>/gi, "");
    else if (format === "strike")
        result = result.replace(/<\/?(?:s|strike|del)\b[^>]*>/gi, "");
    return stripStyles(result, format);
}

function inlineTag(format) {
    switch (format) {
    case "bold": return "b";
    case "italic": return "i";
    case "underline": return "u";
    case "strike": return "s";
    default: return "";
    }
}

function toggleInline(html, plainText, format, enabled) {
    const tag = inlineTag(format);
    if (tag === "")
        return escapeHtml(plainText);

    if (isMultiline(plainText)) {
        const paragraphs = [];
        const selectedLines = lines(plainText);
        for (let i = 0; i < selectedLines.length; ++i) {
            let content = escapeHtml(selectedLines[i]);
            if (enabled)
                content = "<" + tag + ">" + content + "</" + tag + ">";
            paragraphs.push("<p>" + (content || "<br/>") + "</p>");
        }
        return paragraphs.join("");
    }

    const fragment = stripInline(selectedFragment(html, plainText), format);
    if (enabled)
        return "<" + tag + ">" + fragment + "</" + tag + ">";
    // Normal inline styles override the weight or slant of an enclosing heading.
    if (format === "bold")
        return "<span style=\"font-weight:400;\">" + fragment + "</span>";
    if (format === "italic")
        return "<span style=\"font-style:normal;\">" + fragment + "</span>";
    return fragment;
}

function inline(html, plainText, format, enabled) {
    return toggleInline(html, plainText, format, enabled);
}

function block(html, plainText, style) {
    const tag = style === "h1" || style === "h2" ? style : "p";
    if (isMultiline(plainText)) {
        const blocks = [];
        const selectedLines = lines(plainText);
        for (let i = 0; i < selectedLines.length; ++i)
            blocks.push("<" + tag + ">" + (escapeHtml(selectedLines[i]) || "<br/>") + "</" + tag + ">");
        return blocks.join("");
    }
    return "<" + tag + ">" + selectedFragment(html, plainText) + "</" + tag + ">";
}

function bulletList(html, plainText) {
    if (isMultiline(plainText)) {
        const items = [];
        const selectedLines = lines(plainText);
        for (let i = 0; i < selectedLines.length; ++i)
            items.push("<li>" + (escapeHtml(selectedLines[i]) || "<br/>") + "</li>");
        return "<ul>" + items.join("") + "</ul>";
    }
    return "<ul><li>" + selectedFragment(html, plainText) + "</li></ul>";
}

function align(html, plainText, alignment) {
    const value = alignment === "center" || alignment === "right" ? alignment : "left";
    if (isMultiline(plainText)) {
        const blocks = [];
        const selectedLines = lines(plainText);
        for (let i = 0; i < selectedLines.length; ++i) {
            const content = escapeHtml(selectedLines[i]) || "<br/>";
            blocks.push("<p align=\"" + value + "\">" + content + "</p>");
        }
        return blocks.join("");
    }
    return "<p align=\"" + value + "\">" + selectedFragment(html, plainText) + "</p>";
}

function align(html, plainText, alignment) {
    return align(html, plainText, alignment);
}

function fontSize(html, plainText, size) {
    const safeSize = Math.max(8, Math.round(size));
    if (isMultiline(plainText)) {
        const blocks = [];
        const selectedLines = lines(plainText);
        for (let i = 0; i < selectedLines.length; ++i) {
            const content = escapeHtml(selectedLines[i]) || "<br/>";
            blocks.push("<p><span style=\"font-size:" + safeSize + "px;\">" + content + "</span></p>");
        }
        return blocks.join("");
    }
    return "<span style=\"font-size:" + safeSize + "px;\">" + selectedFragment(html, plainText) + "</span>";
}

function wordCount(text) {
    const trimmed = String(text || "").trim();
    return trimmed ? trimmed.split(/\s+/).length : 0;
}

function characterCount(text) {
    return String(text || "").length;
}

function charCount(text) {
    return characterCount(text);
}
