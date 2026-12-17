class_name Formatter

static func bytes_to_megabytes(bytes: float) -> float:
	return ceilf(bytes / 1_048_576)
