#include <lean/lean.h>
#include <zlib.h>

// Only a buffer adapter. The caller sets the output limit and handles
// envelope tags, tape parsing and validation in Lean.
LEAN_EXPORT lean_obj_res aufheben_zlib(b_lean_obj_arg src, uint8_t inflate, size_t limit) {
    uLongf size = limit;
    lean_object *out = lean_alloc_sarray(1, 0, limit);
    int status = (inflate ? uncompress : compress)(
        lean_sarray_cptr(out), &size, lean_sarray_cptr(src), lean_sarray_size(src));
    lean_sarray_set_size(out, status == Z_OK ? size : 0);
    return out;
}
