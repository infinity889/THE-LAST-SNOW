extends RefCounted

const FLAGS := [
	'<path fill="#00a8be" d="M0 0h32v20H0z"/><path fill="none" stroke="#ffe063" stroke-width=".85" d="M4 2l-1 2 2 2-2 2 2 2-2 2 2 2-2 2 1 2"/><g fill="#ffe063"><circle cx="18" cy="8" r="2.5"/><path d="M18 4l.6 1.4h-1.2zM22 8l-1.4.6V7.4zM14 8l1.4-.6v1.2zM15 5l1.4.5-.8.8zM21 5l-.5 1.3-.8-.8zM12 11q4 2 6 1q2 1 6-1q-2 4-6 4q-4 0-6-4z"/></g>',
	'<path fill="#fff" d="M0 0h32v20H0z"/><path fill="#2452a4" d="M0 6.67h32v13.33H0z"/><path fill="#ce313b" d="M0 13.33h32V20H0z"/>',
	'<path fill="#204578" d="M0 0h32v20H0z"/><path stroke="#fff" stroke-width="4" d="M0 0l32 20M32 0L0 20"/><path stroke="#c83045" stroke-width="1.5" d="M0 0l32 20M32 0L0 20"/><path stroke="#fff" stroke-width="6" d="M16 0v20M0 10h32"/><path stroke="#c83045" stroke-width="3.4" d="M16 0v20M0 10h32"/>',
]

static func icon(index: int) -> ImageTexture:
	var image := Image.new()
	image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="32" height="20" viewBox="0 0 32 20">%s</svg>' % FLAGS[index], 2.0)
	return ImageTexture.create_from_image(image)
