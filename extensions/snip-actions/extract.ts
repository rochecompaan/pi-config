// Adapted from @signalridge/pi-code-actions. See NOTICE.
import type { ExtractedCopyItem } from "./copy-items.ts";

type SourceRange = { start: number; end: number };

function isInsideRanges(position: number, ranges: readonly SourceRange[]): boolean {
	return ranges.some((range) => position >= range.start && position < range.end);
}

type SourceLine = { text: string; start: number; end: number };

function splitLines(text: string): SourceLine[] {
	const lines: SourceLine[] = [];
	const linePattern = /([^\r\n]*)(\r?\n|$)/g;
	let match: RegExpExecArray | null;
	while ((match = linePattern.exec(text)) !== null) {
		if (match[0].length === 0) break;
		const lineText = match[1] ?? "";
		lines.push({ text: lineText, start: match.index, end: match.index + lineText.length });
	}
	return lines;
}

const fenceOpenPattern = /^(`{3,}|~{3,})(.*)$/;
const fenceClosePattern = /^(`{3,}|~{3,})[ \t]*$/;

/**
 * Finds fenced code blocks: a run of 3+ backticks or tildes opens a block,
 * and only a run of the same character at least as long closes it.
 */
function extractFencedBlocks(lines: readonly SourceLine[]): {
	items: ExtractedCopyItem[];
	ranges: SourceRange[];
} {
	const items: ExtractedCopyItem[] = [];
	const ranges: SourceRange[] = [];
	for (let index = 0; index < lines.length; index++) {
		const open = fenceOpenPattern.exec(lines[index]!.text);
		if (!open) continue;
		const fence = open[1]!;
		const info = open[2] ?? "";
		if (fence[0] === "`" && info.includes("`")) continue;

		const closeIndex = lines.findIndex((line, candidate) => {
			if (candidate <= index) return false;
			const close = fenceClosePattern.exec(line.text);
			return close !== null && close[1]![0] === fence[0] && close[1]!.length >= fence.length;
		});
		if (closeIndex < 0) continue;

		const start = lines[index]!.start;
		const content = lines
			.slice(index + 1, closeIndex)
			.map((line) => line.text)
			.join("\n");
		const language = info.trim() || undefined;
		ranges.push({ start, end: lines[closeIndex]!.end });
		if (content.length > 0) {
			items.push({ kind: "code", content, sourcePosition: start, ...(language ? { language } : {}) });
		}
		index = closeIndex;
	}
	return { items, ranges };
}

export function extractCopyItems(text: string): ExtractedCopyItem[] {
	const lines = splitLines(text);
	const fenced = extractFencedBlocks(lines);
	const items: ExtractedCopyItem[] = [...fenced.items];
	const fencedRanges = fenced.ranges;
	let match: RegExpExecArray | null;

	const inlinePattern = /(?<!`)`([^`\r\n]+)`(?!`)/g;
	while ((match = inlinePattern.exec(text)) !== null) {
		if (!isInsideRanges(match.index, fencedRanges)) {
			items.push({
				kind: "inline",
				content: match[1] ?? "",
				sourcePosition: match.index,
			});
		}
	}

	let quoteStart = -1;
	let quoteParts: string[] = [];
	const flushQuoteBlock = (): void => {
		if (quoteStart >= 0) {
			const content = quoteParts.join("\n");
			if (content.trim().length > 0) {
				items.push({ kind: "quote", content, sourcePosition: quoteStart });
			}
		}
		quoteStart = -1;
		quoteParts = [];
	};

	let pipeStart = -1;
	let pipeParts: string[] = [];
	const flushPipeBlock = (): void => {
		if (pipeStart >= 0) {
			const content = pipeParts.join("");
			if (content.length > 0) {
				items.push({ kind: "pipe-message", content, sourcePosition: pipeStart });
			}
		}
		pipeStart = -1;
		pipeParts = [];
	};

	for (const { text: line, start: lineStart } of lines) {
		const insideFence = isInsideRanges(lineStart, fencedRanges);
		if (!insideFence && line.startsWith(">")) {
			flushPipeBlock();
			if (quoteStart < 0) quoteStart = lineStart;
			quoteParts.push(line.startsWith("> ") ? line.slice(2) : line.slice(1));
		} else {
			flushQuoteBlock();
			if (!insideFence && line.startsWith("| ")) {
				if (pipeStart < 0) pipeStart = lineStart;
				pipeParts.push(line.slice(2));
			} else {
				flushPipeBlock();
			}
		}
	}
	flushQuoteBlock();
	flushPipeBlock();

	return items.sort((left, right) => left.sourcePosition - right.sourcePosition);
}
