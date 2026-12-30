#!/usr/bin/env bash
#
# Superficial White Matter Surface Generation
#
# Function:
#   -swm
#
# Description:
#   Generates Laplacian-based SWM surfaces at user-defined depths using FreeSurfer or FastSurfer reconstruction outputs.
#
# Input:
#   FreeSurfer/FastSurfer reconstruction directory
#
# Output:
#   Subject-specific SWM surfaces (.surf.gii)
#
# Usage:
#   bash 01_SWM.sh \
#       --recon_dir /path/to/freesurfer(fastSurfer) \
#       --sub sub-001 \
#       --ses ses-01 (optional) \
#       --out /path/to/SWiM_output \
#       --depths 1,2,3 (optional, default: 1,2,3)
#       --threads 4 (optional)
#
# ------------------------------------------------------------ #

set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" #/path/to/SWiM/functions
SWIM_DIR="$(dirname "$SCRIPT_DIR")" #/path/to/SWiM

# ------------------------------------------------------------ #
# 1. Default configuration
# ------------------------------------------------------------ #

RECON_DIR=""
SUB=""
SES=""
OUT=""

SWM_DEPTHS="1,2,3"
THREADS=4
KEEP_TMP=0

# ------------------------------------------------------------ #
# 2. Parse arguments
# ------------------------------------------------------------ #

while [[ $# -gt 0 ]]; do

    case "$1" in

        --recon_dir)
            [[ $# -ge 2 ]] || {
                echo "[ERROR] --recon_dir requires a value."
                exit 1
            }
            RECON_DIR="$2"
            shift 2
            ;;

        --sub)
            [[ $# -ge 2 ]] || {
                echo "[ERROR] --sub requires a value."
                exit 1
            }
            SUB="$2"
            shift 2
            ;;

        --ses)
            [[ $# -ge 2 ]] || {
                echo "[ERROR] --ses requires a value."
                exit 1
            }
            SES="$2"
            shift 2
            ;;

        --out)
            [[ $# -ge 2 ]] || {
                echo "[ERROR] --out requires a value."
                exit 1
            }
            OUT="$2"
            shift 2
            ;;

        --depths)
            [[ $# -ge 2 ]] || {
                echo "[ERROR] --depths requires a value."
                exit 1
            }
            SWM_DEPTHS="$2"
            shift 2
            ;;

        --threads)
            [[ $# -ge 2 ]] || {
                echo "[ERROR] --threads requires a value."
                exit 1
            }
            THREADS="$2"
            shift 2
            ;;

        --keep-tmp)
            [[ $# -ge 1 ]] || {
                echo "[ERROR] --keep-tmp does not require a value."
                exit 1
            }
            KEEP_TMP=1
            shift
            ;;

        -h|--help)
            echo "SWiM -swm: Generate SWM surfaces"
            echo ""
            echo "Required:"
            echo "  --recon_dir  FreeSurfer/FastSurfer SUBJECTS_DIR"
            echo "  --sub        Subject ID"
            echo "  --out        Output directory"
            echo ""
            echo "Optional:"
            echo "  --ses        Session ID"
            echo "  --depths     SWM depths in mm (default: 1,2,3)"
            echo "  --threads    Number of threads (default: 4)"
            echo "  --keep-tmp   Keep temporary files"
            exit 0
            ;;

        *)
            echo "[ERROR] Unknown argument: $1"
            exit 1
            ;;

    esac

done

# ------------------------------------------------------------ #
# 3. Input validation
# ------------------------------------------------------------ #

# 3-1. Check required arguments
for var in RECON_DIR SUB OUT; do

    if [[ -z "${!var}" ]]; then
        echo "[ERROR] Missing required argument: $var"
        exit 1
    fi

done

# 3-2. Validate reconstruction directory
if [[ ! -d "$RECON_DIR" ]]; then
    echo "[ERROR] Reconstruction directory not found: $RECON_DIR"
    exit 1
fi

# 3-3. Validate SWiM installation
if [[ ! -f "$SWIM_DIR/functions/laplace_solver.py" ]] || \
   [[ ! -f "$SWIM_DIR/functions/surface_generator.py" ]]; then
    echo "[ERROR] SWiM installation not found: $SWIM_DIR"
    exit 1
fi

# 3-4. Normalize and validate subject ID
SUB=${SUB#sub-}

if [[ ! "$SUB" =~ ^[A-Za-z0-9]+$ ]]; then
    echo "[ERROR] Invalid subject ID: $SUB"
    exit 1
fi

id="sub-${SUB}"

# 3-5. Normalize and validate session ID
if [[ -n "$SES" ]]; then

    SES=${SES#ses-}

    if [[ ! "$SES" =~ ^[A-Za-z0-9]+$ ]]; then
        echo "[ERROR] Invalid session ID: $SES"
        exit 1
    fi

    ses="ses-${SES}"

else
    ses=""
fi

BIDS_PREFIX="${id}"
if [[ -n "$ses" ]]; then
    BIDS_PREFIX="${id}_${ses}"
fi

# Define subject-specific reconstruction directory
SUBJ_DIR="${RECON_DIR}/${id}"

if [[ -n "$ses" ]]; then
    SUBJ_DIR="${SUBJ_DIR}_${ses}"
fi

# Check subject reconstruction directory
if [[ ! -d "$SUBJ_DIR" ]]; then
    echo "[ERROR] Subject reconstruction directory not found: $SUBJ_DIR"
    exit 1
fi

# 3-6. Validate output directory
if [[ -e "$OUT" && ! -d "$OUT" ]]; then
    echo "[ERROR] Output path is not a directory: $OUT"
    exit 1
fi

# 3-7. Validate number of threads
if [[ ! "$THREADS" =~ ^[1-9][0-9]*$ ]]; then
    echo "[ERROR] THREADS must be a positive integer."
    exit 1
fi

export OMP_NUM_THREADS="$THREADS"

# ------------------------------------------------------------ #
# 4. Validate SWM depths
# ------------------------------------------------------------ #

# Check empty depth input
if [[ -z "$SWM_DEPTHS" ]]; then
    echo "[ERROR] At least one SWM depth must be specified."
    exit 1
fi

# Split depths into an array
IFS=',' read -r -a DEPTH_ARRAY <<< "$SWM_DEPTHS"

NORMALIZED_DEPTHS=()

for depth in "${DEPTH_ARRAY[@]}"; do

    # Validate numeric format (up to two decimal places)
    if ! [[ "$depth" =~ ^[0-9]+([.][0-9]{1,2})?$ ]]; then
        echo "[ERROR] Invalid depth: $depth (use up to two decimal places)"
        exit 1
    fi

    # Validate non-negative values
    if ! awk -v d="$depth" 'BEGIN { exit !(d >= 0) }'; then
        echo "[ERROR] Depth must be zero or greater: $depth"
        exit 1
    fi

    # Normalize depth format
    depth=$(awk -v d="$depth" 'BEGIN { printf "%.2f", d }')

    # Check duplicate depths
    for previous in "${NORMALIZED_DEPTHS[@]}"; do
        if [[ "$previous" == "$depth" ]]; then
            echo "[ERROR] Duplicate depth: $depth"
            exit 1
        fi
    done

    NORMALIZED_DEPTHS+=("$depth")

done

# Convert normalized depths back to a comma-separated string
SWM_DEPTHS=$(IFS=','; echo "${NORMALIZED_DEPTHS[*]}")

# ------------------------------------------------------------ #
# 5. Locate anatomical files
# ------------------------------------------------------------ #

FS_SEG="${SUBJ_DIR}/mri/aparc+aseg.mgz"

if [[ -f "$FS_SEG" ]]; then
    SEG_FORMAT="mgz"
elif [[ -f "${SUBJ_DIR}/mri/aparc+aseg.nii.gz" ]]; then
    FS_SEG="${SUBJ_DIR}/mri/aparc+aseg.nii.gz"
    SEG_FORMAT="nii"
else
    echo "[ERROR] aparc+aseg not found."
    exit 1
fi

LH_WHITE="${SUBJ_DIR}/surf/lh.white"
RH_WHITE="${SUBJ_DIR}/surf/rh.white"

for surf in "$LH_WHITE" "$RH_WHITE"; do
    if [[ ! -f "$surf" ]]; then
        echo "[ERROR] White surface not found: $surf"
        exit 1
    fi
done

# ------------------------------------------------------------ #
# 6. Output and temporary directories
# ------------------------------------------------------------ #

OUT_DIR="${OUT}/${id}"

if [[ -n "$ses" ]]; then
    OUT_DIR="${OUT_DIR}/${ses}"
fi

SURF_DIR="${OUT_DIR}/surf"
INTERMEDIATE_DIR="${OUT_DIR}/intermediate"
CONFIG_DIR="${OUT_DIR}/config"
TMP_DIR="${OUT_DIR}/tmp_swm_$$"

mkdir -p "$SURF_DIR" "$INTERMEDIATE_DIR" "$CONFIG_DIR" "$TMP_DIR"

cleanup() {

    if [[ "$KEEP_TMP" -eq 0 ]]; then
        rm -rf "$TMP_DIR"
    else
        echo "[INFO] Temporary files preserved: $TMP_DIR"
    fi

}

trap cleanup EXIT

# ------------------------------------------------------------ #
# 7. Convert segmentation to NIfTI
# ------------------------------------------------------------ #

echo "[STEP 1] Preparing segmentation"

T1_SEG="${TMP_DIR}/aparc+aseg.nii.gz"

if [[ "$SEG_FORMAT" == "mgz" ]]; then
    mri_convert "$FS_SEG" "$T1_SEG"
else
    cp "$FS_SEG" "$T1_SEG"
fi

[[ -f "$T1_SEG" ]] || {
    echo "[ERROR] Segmentation conversion failed."
    exit 1
}

# ------------------------------------------------------------ #
# 8. Convert white surfaces to GIFTI
# ------------------------------------------------------------ #

echo "[STEP 2] Preparing white surfaces"

for HEMI in L R; do

    if [[ "$HEMI" == "L" ]]; then
        FS_WHITE="$LH_WHITE"
    else
        FS_WHITE="$RH_WHITE"
    fi

    WHITE_GII="${SURF_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_surf-fsnative_label-white.surf.gii"

    mris_convert --to-scanner \
        "$FS_WHITE" \
        "$WHITE_GII"

    [[ -f "$WHITE_GII" ]] || {
        echo "[ERROR] Surface conversion failed: $HEMI"
        exit 1
    }

done

# ------------------------------------------------------------ #
# 9. Generate Laplacian field
# ------------------------------------------------------------ #

echo "[STEP 3] Generating Laplacian field"

WM_LAPLACE="${INTERMEDIATE_DIR}/wm-laplace.nii.gz"

python3 "${SWIM_DIR}/functions/laplace_solver.py" \
    "$T1_SEG" \
    "$WM_LAPLACE"

[[ -f "$WM_LAPLACE" ]] || {
    echo "[ERROR] Laplacian field generation failed."
    exit 1
}

# ------------------------------------------------------------ #
# 10. Generate SWM surfaces
# ------------------------------------------------------------ #

echo "[STEP 4] Generating SWM surfaces"

for HEMI in L R; do

    WHITE_GII="${SURF_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_surf-fsnative_label-white.surf.gii"

    OUTPUT_PREFIX="${SURF_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_surf-fsnative_label-swm-"

    MISSING_DEPTHS=()

    for DEPTH in "${NORMALIZED_DEPTHS[@]}"; do

        EXPECTED_SURF="${OUTPUT_PREFIX}${DEPTH}mm.surf.gii"

        if [[ ! -f "$EXPECTED_SURF" ]]; then
            MISSING_DEPTHS+=("$DEPTH")
        else
            echo "[INFO] Existing: ${HEMI} ${DEPTH} mm"
        fi

    done

    if [[ ${#MISSING_DEPTHS[@]} -gt 0 ]]; then

        DEPTH_LIST=$(IFS=','; echo "${MISSING_DEPTHS[*]}")

        python3 "${SWIM_DIR}/functions/surface_generator.py" \
            "$WHITE_GII" \
            "$WM_LAPLACE" \
            "$OUTPUT_PREFIX" \
            "$DEPTH_LIST" || {
                echo "[ERROR] SWM surface generation failed: ${HEMI}"
                exit 1
            }

    fi

    for DEPTH in "${NORMALIZED_DEPTHS[@]}"; do

        EXPECTED_SURF="${OUTPUT_PREFIX}${DEPTH}mm.surf.gii"

        [[ -f "$EXPECTED_SURF" ]] || {
            echo "[ERROR] Missing output: $EXPECTED_SURF"
            exit 1
        }

    done

done

# ------------------------------------------------------------ #
# 11. Save processing configuration
# ------------------------------------------------------------ #

CONFIG_FILE="${CONFIG_DIR}/${BIDS_PREFIX}_desc-swm_config.tsv"

{
    echo -e "Parameter\tValue"
    echo -e "Subject\t${id}"
    echo -e "Session\t${ses}"
    echo -e "Reconstruction\t${SUBJ_DIR}"
    echo -e "Depths_mm\t${SWM_DEPTHS}"
    echo -e "Segmentation\t${FS_SEG}"
    echo -e "Date\t$(date +%Y-%m-%d)"
    echo -e "Threads\t${THREADS}"
} > "$CONFIG_FILE"

# ------------------------------------------------------------ #
# 12. Completion
# ------------------------------------------------------------ #

echo "------------------------------------------"
echo "[SUCCESS] SWM generation completed"
echo "Subject: ${id}"
echo "Output: ${SURF_DIR}"
echo "Depths: ${SWM_DEPTHS} mm"
echo "------------------------------------------"
