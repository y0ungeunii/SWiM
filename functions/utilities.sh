generate_laplacian() {

    local SEG_NII="$1"
    local WM_LAPLACE="$2"
    local ANAT_SPACE="$3"

    if [[ -f "$WM_LAPLACE" ]]; then

        echo "[INFO] Reusing existing Laplacian field:"
        echo "       $WM_LAPLACE"

    else

        echo "[INFO] Generating Laplacian field in ${ANAT_SPACE} space"

        python3 "${SWIM_DIR}/scripts/laplace_solver.py" \
            "$SEG_NII" \
            "$WM_LAPLACE"

        if [[ ! -s "$WM_LAPLACE" ]]; then
            echo "[ERROR] Laplacian field generation failed."
            return 1
        fi

    fi
}

transform_surface_to_nativepro() {

    local INPUT_SURF="$1"
    local WB_AFFINE="$2"
    local OUTPUT_SURF="$3"
    local NONLINEAR="$4"
    local INVWARP="$5"

    local NO_OFFSET_SURF="${TMP_DIR}/$(basename "$OUTPUT_SURF" .surf.gii)_no_offset.surf.gii"

    # Remove FreeSurfer offset
    python3 "${SWIM_DIR}/functions/removeFSoffset.py" \
        "$INPUT_SURF" \
        "$NO_OFFSET_SURF"

    # Apply affine transformation
    wb_command -surface-apply-affine \
        "$NO_OFFSET_SURF" \
        "$WB_AFFINE" \
        "$OUTPUT_SURF"

    # Apply nonlinear warp if requested
    if [[ "$NONLINEAR" -eq 1 ]]; then

        wb_command -surface-apply-warpfield \
            "$OUTPUT_SURF" \
            "$INVWARP" \
            "$OUTPUT_SURF"

    fi

    [[ -s "$OUTPUT_SURF" ]] || {
        echo "[ERROR] Surface transformation failed: $OUTPUT_SURF"
        return 1
    }
}

convert_surface_to_gifti() {

    local INPUT_SURF="$1"
    local OUTPUT_SURF="$2"

    python3 "${SWIM_DIR}/functions/io_mesh.py" \
        "$INPUT_SURF" \
        "$OUTPUT_SURF"

    if [[ ! -s "$OUTPUT_SURF" ]]; then
        echo "[ERROR] Surface conversion failed: $OUTPUT_SURF"
        return 1
    fi
}