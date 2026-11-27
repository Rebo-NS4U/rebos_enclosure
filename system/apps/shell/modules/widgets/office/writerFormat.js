.pragma library

// Simple HTML formatting helpers for the Writer editor.
// These operate on the raw HTML string returned by TextEdit.text when
// textFormat is TextEdit.RichText.

function escapeHtml(text) {
    return text.replace(/&/g, "&amp;")
               .replace(/</g, "&lt;")
               .replace(/>/g, "&gt;");
}

function stripTags(html, tag) {
    const open = new RegExp("<" + tag + "[^>]*>", "gi");
    const close = new RegExp("</" + tag + ">", "gi");
    return html.replace(open, "").replace(close, "");
}

function toggleInline(html, selectedText, tag) {
    if (!selectedText) return html;
    const escaped = escapeHtml(selectedText);
    const pattern = new RegExp("(^|>)(" + escaped.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + ")(<|$)", "g");
    let toggled = false;
    let result = html.replace(pattern, function(match, before, text, after) {
        toggled = true;
        return before + "<" + tag + ">" + text + "</" + tag + ">" + after;
    });
    if (!toggled) {
        result = html.replace(escaped, "<" + tag + ">" + escaped + "</" + tag + ">");
    }
    return result;
}

function applyHeading(html, selectedText, level) {
    if (!selectedText) return html;
    const tag = "h" + level;
    // Find the paragraph containing the selected text and replace its block tag.
    const idx = html.indexOf(selectedText);
    if (idx < 0) return html;
    const before = html.slice(0, idx);
    const after = html.slice(idx + selectedText.length);
    const open = before.lastIndexOf("<");
    const close = after.indexOf(">");
    if (open < 0 || close < 0) return html;
    const blockStart = before.slice(open);
    const blockEnd = after.slice(0, close + 1);
    const match = blockStart.match(/<(p|h[1-6])(\s+[^>]*)?$/i);
    if (!match) {
        // No existing block tag; wrap selection.
        return before + "<" + tag + ">" + selectedText + "</" + tag + ">" + after;
    }
    const newStart = "<" + tag + (match[2] || "") + ">";
    const newEnd = "</" + tag + ">";
    return before.slice(0, open) + newStart + selectedText + newEnd + after.slice(close + 1);
}

function applyBody(html, selectedText) {
    return applyHeading(html, selectedText, 0); // 0 means <p>
}

function applyAlignment(html, selectedText, align) {
    if (!selectedText) return html;
    const idx = html.indexOf(selectedText);
    if (idx < 0) return html;
    const before = html.slice(0, idx);
    const after = html.slice(idx + selectedText.length);
    const open = before.lastIndexOf("<");
    const close = after.indexOf(">");
    if (open < 0 || close < 0) return html;
    const blockStart = before.slice(open);
    const match = blockStart.match(/<(p|h[1-6])(\s+[^>]*)?$/i);
    if (!match) return html;
    let attrs = match[2] || "";
    attrs = attrs.replace(/\s*align="[^"]*"/gi, "").replace(/\s*style="[^"]*"/gi, "");
    const style = "text-align:" + align + ";";
    const newStart = "<" + match[1] + attrs + " style=\"" + style + "\">";
    return before.slice(0, open) + newStart + selectedText + "</" + match[1] + ">" + after.slice(close + 1);
}

function applyBullet(html, selectedText) {
    if (!selectedText) return html;
    const wrapped = "<ul><li>" + selectedText + "</li></ul>";
    return html.replace(selectedText, wrapped);
}

function changeFontSize(html, selectedText, delta) {
    if (!selectedText) return html;
    const sizeMatch = html.match(/font-size:(\d+)px/);
    let size = sizeMatch ? parseInt(sizeMatch[1], 10) : 16;
    size = Math.max(8, size + delta);
    const wrapped = "<span style=\"font-size:" + size + "px;\">" + selectedText + "</span>";
    return html.replace(selectedText, wrapped);
}

function wordCount(text) {
    return text.trim().split(/\s+/).filter(function(w) { return w.length > 0; }).length;
}

function charCount(text) {
    return text.length;
}
