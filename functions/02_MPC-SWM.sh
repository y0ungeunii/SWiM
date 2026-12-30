#!/usr/bin/env bash
#
# Superficial White Matter Microstructural Profile and MPC Generation
#
# Function:
#   -MPC-SWM
#
# Description:
#   Generates SWM microstructural intensity profiles and
#   microstructural profile covariance (MPC) matrices
#   using user-defined quantitative MRI maps.
#
# Input:
#   - FreeSurfer/FastSurfer reconstruction
#   - Optional anatomical reference image (T1w or T2w)
#   - Quantitative MRI map
#   - Optional registration image
#
# Output:
#   - SWM intensity profiles
#   - SWM MPC matrices
#
# Usage:
#    bash 02_MPC-SWM.sh \
#        --recon-dir /path/to/freesurfer(fastsurfer) \
#        --sub sub-001 \
#        --ses ses-01 (optional) \
#        --out /path/to/SWiM_output \
#        --mpc-acq T1map \
#        --microstructural-img /path/to/sub-001_T1map.nii.gz \
#        --microstructural-reg /path/to/sub-001_T1map.nii.gz (optional, default: microstructural_img) \
#        --reg-nonlinear (optional, default: linear) \
#        --anat-img /path/to/anatomical_image.nii.gz (optional, default: FreeSurfer T1w or T2w) \
#        --swm-depths 0,0.5,1,1.5,2,2.5,3 (optional) \
#        --threads 4 (optional, default: 4)
#        --keep-tmp (optional, default: delete temporary files)
# 
# ------------------------------------------------------------ #

set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SWIM_DIR="$(dirname "$SCRIPT_DIR")"

# ------------------------------------------------------------ #
# 1. Default configuration
# ------------------------------------------------------------ #

RECON_DIR=""
SUB=""
SES=""
OUT=""

ANAT_IMG=""
MPC_ACQ=""
MICROSTRUCTURAL_IMG=""
MICROSTRUCTURAL_REG=""

# Default sampling: 0.0 to 3.0 mm, every 0.2 mm
SWM_DEPTHS="0.0,0.2,0.4,0.6,0.8,1.0,1.2,1.4,1.6,1.8,2.0,2.2,2.4,2.6,2.8,3.0"

THREADS=4
KEEP_TMP=0
NONLINEAR=0

# ------------------------------------------------------------ #
# 2. Parse arguments
# ------------------------------------------------------------ #

while [[ $# -gt 0 ]]; do

    case "$1" in

        --recon-dir)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --recon-dir requires a value."
                exit 1
            }
            RECON_DIR="$2"
            shift 2
            ;;

        --sub)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --sub requires a value."
                exit 1
            }
            SUB="$2"
            shift 2
            ;;

        --ses)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --ses requires a value."
                exit 1
            }
            SES="$2"
            shift 2
            ;;

        --out)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --out requires a value."
                exit 1
            }
            OUT="$2"
            shift 2
            ;;

        --anat-img)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --anat-img requires a value."
                exit 1
            }
            ANAT_IMG="$2"
            shift 2
            ;;

        --mpc-acq)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --mpc-acq requires a value."
                exit 1
            }
            MPC_ACQ="$2"
            shift 2
            ;;

        --microstructural-img)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --microstructural-img requires a value."
                exit 1
            }
            MICROSTRUCTURAL_IMG="$2"
            shift 2
            ;;

        --microstructural-reg)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --microstructural-reg requires a value."
                exit 1
            }
            MICROSTRUCTURAL_REG="$2"
            shift 2
            ;;  

        --swm-depths)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --swm-depths requires a value."
                exit 1
            }
            SWM_DEPTHS="$2"
            shift 2
            ;;

        --threads)
            [[ $# -ge 2 && "$2" != --* ]] || {
                echo "[ERROR] --threads requires a value."
                exit 1
            }
            THREADS="$2"
            shift 2
            ;;

        --reg-nonlinear)
            NONLINEAR=1
            shift
            ;;

        --keep-tmp)
            KEEP_TMP=1
            shift
            ;;

        -h|--help)
            echo "SWiM -mpc-swm: Generate SWM intensity profiles and MPC"
            echo ""
            echo "Required:"
            echo "  --recon-dir             FreeSurfer/FastSurfer SUBJECTS_DIR"
            echo "  --sub                   Subject ID"
            echo "  --out                   Output directory"
            echo "  --mpc-acq               MPC acquisition type"
            echo "  --microstructural-img   Microstructural image to sample"
            echo ""
            echo "Optional:"
            echo "  --ses                   Session ID"
            echo "  --anat-img              Anatomical reference image (optional, default: FreeSurfer T1.mgz)"
            echo "  --microstructural-reg   Image used for microstructural registration (default: microstructural image)"
            echo "  --swm-depths            SWM sampling depths in mm"
            echo "                          (default: 0.0 to 3.0 mm, 0.2 mm interval)"
            echo "  --threads               Number of threads (default: 4)"
            echo "  --reg-nonlinear         Use nonlinear registration (default: linear)"
            echo "  --keep-tmp              Keep temporary files (default: delete)"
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

for var in RECON_DIR SUB OUT MPC_ACQ MICROSTRUCTURAL_IMG; do

    if [[ -z "${!var}" ]]; then
        echo "[ERROR] Missing required argument: $var"
        exit 1
    fi

done

# 3-2. Validate input files and directories

if [[ ! -d "$RECON_DIR" ]]; then
    echo "[ERROR] Reconstruction directory not found: $RECON_DIR"
    exit 1
fi

if [[ ! -f "$MICROSTRUCTURAL_IMG" ]]; then
    echo "[ERROR] Microstructural image not found: $MICROSTRUCTURAL_IMG"
    exit 1
fi

# Check optional anatomical image
if [[ -n "$ANAT_IMG" && ! -f "$ANAT_IMG" ]]; then
    echo "[ERROR] Anatomical image not found: $ANAT_IMG"
    exit 1
fi

# Registration image defaults to microstructural image
if [[ -z "$MICROSTRUCTURAL_REG" ]]; then
    MICROSTRUCTURAL_REG="$MICROSTRUCTURAL_IMG"
fi

if [[ ! -f "$MICROSTRUCTURAL_REG" ]]; then
    echo "[ERROR] Registration image not found: $MICROSTRUCTURAL_REG"
    exit 1
fi

# 3-3. Validate SWiM installation

for script in laplace_solver.py surface_generator.py; do

    if [[ ! -f "${SWIM_DIR}/scripts/${script}" ]]; then
        echo "[ERROR] Missing SWiM function: ${script}"
        exit 1
    fi

done

# 3-4. Normalize subject ID

SUB=${SUB#sub-}

if [[ ! "$SUB" =~ ^[A-Za-z0-9]+$ ]]; then
    echo "[ERROR] Invalid subject ID: $SUB"
    exit 1
fi

id="sub-${SUB}"

# 3-5. Normalize session ID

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

# 3-6. Define reconstruction directory

SUBJ_DIR="${RECON_DIR}/${BIDS_PREFIX}"

if [[ ! -d "$SUBJ_DIR" ]]; then
    echo "[ERROR] Subject reconstruction directory not found: $SUBJ_DIR"
    exit 1
fi

# Check required FreeSurfer directories
for dir in mri surf; do

    if [[ ! -d "${SUBJ_DIR}/${dir}" ]]; then
        echo "[ERROR] Missing FreeSurfer directory: ${SUBJ_DIR}/${dir}"
        exit 1
    fi

done

# 3-7. Define anatomical reference image

if [[ -z "$ANAT_IMG" ]]; then
    ANAT_REF="${SUBJ_DIR}/mri/T1.mgz"
else
    ANAT_REF="$ANAT_IMG"
fi

if [[ ! -f "$ANAT_REF" ]]; then
    echo "[ERROR] Anatomical reference image not found: $ANAT_REF"
    exit 1
fi


# 3-8. Validate MPC acquisition label

if [[ ! "$MPC_ACQ" =~ ^[A-Za-z0-9_-]+$ ]]; then
    echo "[ERROR] Invalid MPC acquisition label: $MPC_ACQ"
    exit 1
fi

# 3-9. Validate output directory

if [[ -e "$OUT" && ! -d "$OUT" ]]; then
    echo "[ERROR] Output path is not a directory: $OUT"
    exit 1
fi


# 3-10. Validate threads

if [[ ! "$THREADS" =~ ^[1-9][0-9]*$ ]]; then
    echo "[ERROR] THREADS must be a positive integer."
    exit 1
fi

export OMP_NUM_THREADS="$THREADS"

source "${SWIM_DIR}/functions/utility.sh"

# ------------------------------------------------------------ #
# 4. Validate SWM sampling depths
# ------------------------------------------------------------ #

if [[ -z "$SWM_DEPTHS" ]]; then
    echo "[ERROR] At least one SWM depth must be specified."
    exit 1
fi

# Check for empty entries
if [[ "$SWM_DEPTHS" == ,* || "$SWM_DEPTHS" == *, ]]; then
    echo "[ERROR] Invalid depth list: empty depth detected."
    exit 1
fi

IFS=',' read -r -a DEPTH_ARRAY <<< "$SWM_DEPTHS"

NORMALIZED_DEPTHS=()

for depth in "${DEPTH_ARRAY[@]}"; do

    # Validate numeric format
    if ! [[ "$depth" =~ ^[0-9]+([.][0-9]{1,2})?$ ]]; then
        echo "[ERROR] Invalid depth: $depth"
        exit 1
    fi

    # Validate non-negative values
    if ! awk -v d="$depth" 'BEGIN { exit !(d >= 0) }'; then
        echo "[ERROR] Depth must be zero or greater: $depth"
        exit 1
    fi

    # Normalize to two decimal places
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

# Reconstruct normalized depth string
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

ANAT_DIR="${OUT_DIR}/anat"
SURF_DIR="${OUT_DIR}/surf"
INTERMEDIATE_DIR="${OUT_DIR}/intermediate"
CONFIG_DIR="${OUT_DIR}/config"
MPC_DIR="${OUT_DIR}/mpc"
XFM_DIR="${OUT_DIR}/xfm"

TMP_DIR="${OUT_DIR}/tmp_mpc_swm_$$"

mkdir -p \
    "$ANAT_DIR" \
    "$SURF_DIR" \
    "$INTERMEDIATE_DIR" \
    "$CONFIG_DIR" \
    "$MPC_DIR" \
    "$XFM_DIR" \
    "$TMP_DIR"

cleanup() {

    if [[ "$KEEP_TMP" -eq 0 ]]; then
        rm -rf "$TMP_DIR"
    else
        echo "[INFO] Temporary files preserved: $TMP_DIR"
    fi

}

trap cleanup EXIT



# ------------------------------------------------------------ #
# 7. Determine anatomical reference space
# ------------------------------------------------------------ #

echo "[STEP 1] Determining anatomical reference space"

if [[ -z "$ANAT_IMG" ]]; then

    # Use FreeSurfer native space
    ANAT_SPACE="fsnative"
    ANAT_REF="${SUBJ_DIR}/mri/T1.mgz"

    echo "[INFO] Using FreeSurfer anatomical space"
    echo "       Space: ${ANAT_SPACE}"
    echo "       Reference: ${ANAT_REF}"

else

    # Use user-provided anatomical image
    ANAT_SPACE="nativepro"
    ANAT_REF="$ANAT_IMG"

    echo "[INFO] Using user-provided anatomical space"
    echo "       Space: ${ANAT_SPACE}"
    echo "       Reference: ${ANAT_REF}"

fi

# ------------------------------------------------------------ #
# Prepare anatomical reference in NIfTI format
# ------------------------------------------------------------ #

ANAT_REF_NII="${ANAT_DIR}/${BIDS_PREFIX}_space-${ANAT_SPACE}_desc-anat.nii.gz"

mri_convert \
    "$ANAT_REF" \
    "$ANAT_REF_NII"

[[ -s "$ANAT_REF_NII" ]] || {
    echo "[ERROR] Anatomical reference preparation failed:"
    echo "        $ANAT_REF_NII"
    exit 1
}

echo "[INFO] Anatomical reference prepared:"
echo "       $ANAT_REF_NII"


# ------------------------------------------------------------ #
# 8. Transform anatomical data to reference space
# ------------------------------------------------------------ #

echo "[STEP 2] Preparing anatomical data in ${ANAT_SPACE} space"

# ------------------------------------------------------------ #
# 8-1. Prepare fsnative segmentation and white surfaces
# ------------------------------------------------------------ #

FS_SEG_NII="${TMP_DIR}/${BIDS_PREFIX}_space-fsnative_dseg.nii.gz"

LH_WHITE_FS_GII="${SURF_DIR}/${BIDS_PREFIX}_hemi-L_space-fsnative_label-white.surf.gii"
RH_WHITE_FS_GII="${SURF_DIR}/${BIDS_PREFIX}_hemi-R_space-fsnative_label-white.surf.gii"

# Convert FreeSurfer segmentation to NIfTI
mri_convert \
    "$FS_SEG" \
    "$FS_SEG_NII"

[[ -s "$FS_SEG_NII" ]] || {
    echo "[ERROR] Failed to convert FreeSurfer segmentation to NIfTI."
    exit 1
}

# Convert FreeSurfer white surfaces to GIFTI
convert_surface_to_gifti "$LH_WHITE" "$LH_WHITE_FS_GII"
convert_surface_to_gifti "$RH_WHITE" "$RH_WHITE_FS_GII"

[[ -s "$LH_WHITE_FS_GII" && -s "$RH_WHITE_FS_GII" ]] || {
    echo "[ERROR] Failed to convert FreeSurfer white surfaces to GIFTI."
    exit 1
}

# ------------------------------------------------------------ #
# 8-2. Prepare anatomical data in the selected reference space
# ------------------------------------------------------------ #

SEG_NII="${ANAT_DIR}/${BIDS_PREFIX}_space-${ANAT_SPACE}_dseg.nii.gz"

LH_WHITE_REF="${SURF_DIR}/${BIDS_PREFIX}_hemi-L_space-${ANAT_SPACE}_label-white.surf.gii"
RH_WHITE_REF="${SURF_DIR}/${BIDS_PREFIX}_hemi-R_space-${ANAT_SPACE}_label-white.surf.gii"

if [[ "$ANAT_SPACE" == "fsnative" ]]; then

    echo "[INFO] Using anatomical data in fsnative space"

    cp "$FS_SEG_NII" "$SEG_NII"

    cp "$LH_WHITE_FS_GII" "$LH_WHITE_REF"
    cp "$RH_WHITE_FS_GII" "$RH_WHITE_REF"

else

    echo "[INFO] Transforming anatomical data to nativepro space"

    # -------------------------------------------------------- #
    # 8-2-1. Register fsnative T1 to nativepro anatomical image
    # -------------------------------------------------------- #

    FS_T1W_NII="${ANAT_DIR}/${BIDS_PREFIX}_space-fsnative_T1w.nii.gz"

    FS2NATIVEPRO_PREFIX="${XFM_DIR}/${BIDS_PREFIX}_from-fsnative_to-nativepro_"

    MAT_FS2NATIVEPRO="${FS2NATIVEPRO_PREFIX}0GenericAffine.mat"
    WARP_FS2NATIVEPRO="${FS2NATIVEPRO_PREFIX}1Warp.nii.gz"
    INVWARP_FS2NATIVEPRO="${FS2NATIVEPRO_PREFIX}1InverseWarp.nii.gz"

    mri_convert \
        "${SUBJ_DIR}/mri/T1.mgz" \
        "$FS_T1W_NII"

    [[ -s "$FS_T1W_NII" ]] || {
        echo "[ERROR] Failed to convert FreeSurfer T1 to NIfTI."
        exit 1
    }

    if [[ "$NONLINEAR" -eq 1 ]]; then
        REG_TYPE="s"
    else
        REG_TYPE="a"
    fi

    # Run registration if required transforms are missing
    if [[ ! -s "$MAT_FS2NATIVEPRO" ]] || \
       [[ "$NONLINEAR" -eq 1 && \
          ( ! -s "$WARP_FS2NATIVEPRO" || ! -s "$INVWARP_FS2NATIVEPRO" ) ]]; then

        antsRegistrationSyN.sh \
            -d 3 \
            -f "$ANAT_REF_NII" \
            -m "$FS_T1W_NII" \
            -o "$FS2NATIVEPRO_PREFIX" \
            -t "$REG_TYPE" \
            -n "$THREADS"

    fi

    [[ -s "$MAT_FS2NATIVEPRO" ]] || {
        echo "[ERROR] fsnative-to-nativepro affine registration failed."
        exit 1
    }

    if [[ "$NONLINEAR" -eq 1 ]]; then

        [[ -s "$WARP_FS2NATIVEPRO" && -s "$INVWARP_FS2NATIVEPRO" ]] || {
            echo "[ERROR] Nonlinear warp fields not found."
            exit 1
        }

    fi

    # -------------------------------------------------------- #
    # 8-2-2. Transform segmentation to nativepro space
    # -------------------------------------------------------- #

    if [[ "$NONLINEAR" -eq 1 ]]; then

        antsApplyTransforms \
            -d 3 \
            -i "$FS_SEG_NII" \
            -r "$ANAT_REF_NII" \
            -o "$SEG_NII" \
            -t "$WARP_FS2NATIVEPRO" \
            -t "$MAT_FS2NATIVEPRO" \
            -n GenericLabel

    else

        antsApplyTransforms \
            -d 3 \
            -i "$FS_SEG_NII" \
            -r "$ANAT_REF_NII" \
            -o "$SEG_NII" \
            -t "$MAT_FS2NATIVEPRO" \
            -n GenericLabel

    fi

    [[ -s "$SEG_NII" ]] || {
        echo "[ERROR] Segmentation transformation failed."
        exit 1
    }

    # -------------------------------------------------------- #
    # 8-2-3. Transform white surfaces to nativepro space
    # -------------------------------------------------------- #

    # NOTE:
    # The ANTs affine must be converted to a Workbench-compatible
    # NIfTI world affine, with the correct transform direction.
    #
    # This conversion must be verified before finalizing the
    # surface transformation function.

    WB_AFFINE="${XFM_DIR}/${BIDS_PREFIX}_from-fsnative_to-nativepro_wb.mat"

    # Existing conversion step is provisional.
    c3d_affine_tool \
        -itk "$MAT_FS2NATIVEPRO" \
        -o "$WB_AFFINE" \
        -inv

    [[ -s "$WB_AFFINE" ]] || {
        echo "[ERROR] Failed to convert ANTs affine."
        exit 1
    }

    transform_surface_to_nativepro \
        "$LH_WHITE_FS_GII" \
        "$WB_AFFINE" \
        "$LH_WHITE_REF" \
        "$NONLINEAR" \
        "$INVWARP_FS2NATIVEPRO"

    transform_surface_to_nativepro \
        "$RH_WHITE_FS_GII" \
        "$WB_AFFINE" \
        "$RH_WHITE_REF" \
        "$NONLINEAR" \
        "$INVWARP_FS2NATIVEPRO"

fi

# ------------------------------------------------------------ #
# 8-3. Validate anatomical outputs
# ------------------------------------------------------------ #

for file in "$SEG_NII" "$LH_WHITE_REF" "$RH_WHITE_REF"; do

    [[ -s "$file" ]] || {
        echo "[ERROR] Anatomical output not found or empty:"
        echo "        $file"
        exit 1
    }

done

echo "[INFO] Anatomical data preparation completed."

# TODO:
# Verify coordinate conventions between FreeSurfer surface RAS,
# ANTs transforms, and Workbench surface transformations.
#
# Validate affine direction and inverse warpfield application
# using actual anatomical data.


# ------------------------------------------------------------ #
# 9. Generate Laplacian field
# ------------------------------------------------------------ #

echo "[STEP 3] Generating Laplacian field in ${ANAT_SPACE} space"

WM_LAPLACE="${INTERMEDIATE_DIR}/${BIDS_PREFIX}_space-${ANAT_SPACE}_wm-laplace.nii.gz"

generate_laplacian \
    "$SEG_NII" \
    "$WM_LAPLACE" \
    "$ANAT_SPACE"

[[ -s "$WM_LAPLACE" ]] || {
    echo "[ERROR] Laplacian field generation failed:"
    echo "        $WM_LAPLACE"
    exit 1
}

echo "[INFO] Laplacian field generated:"
echo "       $WM_LAPLACE"


# ------------------------------------------------------------ #
# 10. Register microstructural image
# ------------------------------------------------------------ #

echo "[STEP 4] Registering microstructural image to ${ANAT_SPACE} space"

# ------------------------------------------------------------ #
# 10-1. Define registration outputs
# ------------------------------------------------------------ #

QMRI2ANAT_PREFIX="${XFM_DIR}/${BIDS_PREFIX}_from-${MPC_ACQ}_to-${ANAT_SPACE}_"

MAT_QMRI2ANAT="${QMRI2ANAT_PREFIX}0GenericAffine.mat"
WARP_QMRI2ANAT="${QMRI2ANAT_PREFIX}1Warp.nii.gz"
INVWARP_QMRI2ANAT="${QMRI2ANAT_PREFIX}1InverseWarp.nii.gz"


# ------------------------------------------------------------ #
# 10-2. Select registration type
# ------------------------------------------------------------ #

if [[ "$NONLINEAR" -eq 1 ]]; then
    QMRI_REG_TYPE="s"
else
    QMRI_REG_TYPE="a"
fi


# ------------------------------------------------------------ #
# 10-3. Run microstructural image registration
# ------------------------------------------------------------ #

if [[ ! -s "$MAT_QMRI2ANAT" ]] || \
   [[ "$NONLINEAR" -eq 1 && \
      ( ! -s "$WARP_QMRI2ANAT" || ! -s "$INVWARP_QMRI2ANAT" ) ]]; then

    echo "[INFO] Running microstructural image registration"

    antsRegistrationSyN.sh \
        -d 3 \
        -f "$ANAT_REF_NII" \
        -m "$MICROSTRUCTURAL_REG" \
        -o "$QMRI2ANAT_PREFIX" \
        -t "$QMRI_REG_TYPE" \
        -n "$THREADS"

else

    echo "[INFO] Reusing existing registration transforms"

fi


# ------------------------------------------------------------ #
# 10-4. Validate registration outputs
# ------------------------------------------------------------ #

[[ -s "$MAT_QMRI2ANAT" ]] || {
    echo "[ERROR] Microstructural affine registration failed."
    exit 1
}

if [[ "$NONLINEAR" -eq 1 ]]; then

    [[ -s "$WARP_QMRI2ANAT" ]] || {
        echo "[ERROR] Microstructural nonlinear warp not found."
        exit 1
    }

    [[ -s "$INVWARP_QMRI2ANAT" ]] || {
        echo "[ERROR] Microstructural inverse warp not found."
        exit 1
    }

fi

echo "[INFO] Microstructural image registration completed."


# ------------------------------------------------------------ #
# 11. Resample microstructural image
# ------------------------------------------------------------ #

echo "[STEP 5] Resampling ${MPC_ACQ} image to ${ANAT_SPACE} space"


# ------------------------------------------------------------ #
# 11-1. Define output image
# ------------------------------------------------------------ #

QMRI_REF="${ANAT_DIR}/${BIDS_PREFIX}_space-${ANAT_SPACE}_acq-${MPC_ACQ}_desc-resampled.nii.gz"


# ------------------------------------------------------------ #
# 11-2. Apply registration transforms
# ------------------------------------------------------------ #

if [[ "$NONLINEAR" -eq 1 ]]; then

    antsApplyTransforms \
        -d 3 \
        -i "$MICROSTRUCTURAL_IMG" \
        -r "$ANAT_REF_NII" \
        -o "$QMRI_REF" \
        -t "$WARP_QMRI2ANAT" \
        -t "$MAT_QMRI2ANAT" \
        -n Linear || {
            echo "[ERROR] Microstructural image resampling failed."
            exit 1
        }

else

    antsApplyTransforms \
        -d 3 \
        -i "$MICROSTRUCTURAL_IMG" \
        -r "$ANAT_REF_NII" \
        -o "$QMRI_REF" \
        -t "$MAT_QMRI2ANAT" \
        -n Linear || {
            echo "[ERROR] Microstructural image resampling failed."
            exit 1
        }

fi


# ------------------------------------------------------------ #
# 11-3. Validate resampled image
# ------------------------------------------------------------ #

[[ -s "$QMRI_REF" ]] || {
    echo "[ERROR] Resampled microstructural image not found or empty:"
    echo "        $QMRI_REF"
    exit 1
}

echo "[INFO] Microstructural image resampling completed:"
echo "       $QMRI_REF"



# ------------------------------------------------------------ #
# 12. Generate SWM sampling surfaces
# ------------------------------------------------------------ #

echo "[STEP 6] Generating SWM sampling surfaces"


# ------------------------------------------------------------ #
# 12-1. Define output surface prefixes
# ------------------------------------------------------------ #

LH_SWM_PREFIX="${TMP_DIR}/${BIDS_PREFIX}_hemi-L_space-${ANAT_SPACE}_label-swm_depth-"
RH_SWM_PREFIX="${TMP_DIR}/${BIDS_PREFIX}_hemi-R_space-${ANAT_SPACE}_label-swm_depth-"


# ------------------------------------------------------------ #
# 12-2. Generate left and right SWM surfaces
# ------------------------------------------------------------ #

[[ -s "$WM_LAPLACE" ]] || {
    echo "[ERROR] Laplacian field not found or empty:"
    echo "        $WM_LAPLACE"
    exit 1
}

for HEMI in L R; do

    if [[ "$HEMI" == "L" ]]; then
        WHITE_SURF="$LH_WHITE_REF"
        SWM_PREFIX="$LH_SWM_PREFIX"
    else
        WHITE_SURF="$RH_WHITE_REF"
        SWM_PREFIX="$RH_SWM_PREFIX"
    fi

    [[ -s "$WHITE_SURF" ]] || {
        echo "[ERROR] White surface not found or empty:"
        echo "        $WHITE_SURF"
        exit 1
    }

    echo "[INFO] Generating ${HEMI} hemisphere SWM surfaces"

    python3 "${SWIM_DIR}/scripts/surface_generator.py" \
        "$WHITE_SURF" \
        "$WM_LAPLACE" \
        "$SWM_PREFIX" \
        "$SWM_DEPTHS" || {
            echo "[ERROR] Failed to generate ${HEMI} hemisphere SWM surfaces."
            exit 1
        }

done


# ------------------------------------------------------------ #
# 12-3. Validate generated SWM surfaces
# ------------------------------------------------------------ #

IFS=',' read -r -a DEPTH_ARRAY <<< "$SWM_DEPTHS"

for depth in "${DEPTH_ARRAY[@]}"; do

    DEPTH_STR=$(awk -v d="$depth" 'BEGIN { printf "%.2f", d }')

    for HEMI in L R; do

        if [[ "$HEMI" == "L" ]]; then
            SWM_SURF="${LH_SWM_PREFIX}${DEPTH_STR}mm.surf.gii"
        else
            SWM_SURF="${RH_SWM_PREFIX}${DEPTH_STR}mm.surf.gii"
        fi

        [[ -s "$SWM_SURF" ]] || {
            echo "[ERROR] SWM surface generation failed:"
            echo "        $SWM_SURF"
            exit 1
        }

    done

done

echo "[INFO] SWM sampling surfaces generated successfully."


# ------------------------------------------------------------ #
# 13. Sample microstructural profiles
# ------------------------------------------------------------ #

echo "[STEP 7] Sampling ${MPC_ACQ} profiles"

# ------------------------------------------------------------ #
# 13-1. Sample microstructural intensity in anatomical space
# ------------------------------------------------------------ #

echo "[INFO] Sampling microstructural intensity in ${ANAT_SPACE} space"

IFS=',' read -r -a DEPTH_ARRAY <<< "$SWM_DEPTHS"

for HEMI in L R; do

    if [[ "$HEMI" == "L" ]]; then
        SWM_PREFIX="$LH_SWM_PREFIX"
    else
        SWM_PREFIX="$RH_SWM_PREFIX"
    fi

    for depth in "${DEPTH_ARRAY[@]}"; do

        DEPTH_STR=$(awk -v d="$depth" 'BEGIN { printf "%.2f", d }')

        SWM_SURF="${SWM_PREFIX}${DEPTH_STR}mm.surf.gii"

        PROFILE="${TMP_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-${ANAT_SPACE}_map-${MPC_ACQ}_label-swm_depth-${DEPTH_STR}mm.func.gii"

        [[ -s "$SWM_SURF" ]] || {
            echo "[ERROR] SWM surface not found:"
            echo "        $SWM_SURF"
            exit 1
        }

        echo "[INFO] Sampling ${HEMI} hemisphere at ${DEPTH_STR} mm"

        wb_command -volume-to-surface-mapping \
            "$QMRI_REF" \
            "$SWM_SURF" \
            "$PROFILE" \
            -trilinear || {
                echo "[ERROR] Intensity sampling failed:"
                echo "        $PROFILE"
                exit 1
            }

        [[ -s "$PROFILE" ]] || {
            echo "[ERROR] Profile not found or empty:"
            echo "        $PROFILE"
            exit 1
        }

    done
done

# ------------------------------------------------------------ #
# 13-2. Resample profiles to fsLR-32k and fsLR-5k
# ------------------------------------------------------------ #

echo "[INFO] Resampling profiles to fsLR-32k and fsLR-5k"

SURFACE_DIR="${SWIM_DIR}/surfaces"

FSLR32K_SPHERE_L="${SURFACE_DIR}/fsLR-32k.L.sphere.reg.surf.gii"
FSLR32K_SPHERE_R="${SURFACE_DIR}/fsLR-32k.R.sphere.reg.surf.gii"

FSLR5K_SPHERE_L="${SURFACE_DIR}/fsLR-5k.L.sphere.reg.surf.gii"
FSLR5K_SPHERE_R="${SURFACE_DIR}/fsLR-5k.R.sphere.reg.surf.gii"

for HEMI in L R; do

    if [[ "$HEMI" == "L" ]]; then
        NATIVE_SPHERE="${SUBJ_DIR}/surf/lh.sphere.reg"
        FSLR32K_SPHERE="$FSLR32K_SPHERE_L"
        FSLR5K_SPHERE="$FSLR5K_SPHERE_L"
    else
        NATIVE_SPHERE="${SUBJ_DIR}/surf/rh.sphere.reg"
        FSLR32K_SPHERE="$FSLR32K_SPHERE_R"
        FSLR5K_SPHERE="$FSLR5K_SPHERE_R"
    fi

    NATIVE_SPHERE_GII="${TMP_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_sphere.reg.surf.gii"

    python3 "${SWIM_DIR}/functions/io_mesh.py" \
        "$NATIVE_SPHERE" \
        "$NATIVE_SPHERE_GII" || {
            echo "[ERROR] Failed to convert native registered sphere."
            exit 1
        }

    [[ -s "$NATIVE_SPHERE_GII" ]] || {
        echo "[ERROR] Native registered sphere not found:"
        echo "        $NATIVE_SPHERE_GII"
        exit 1
    }

    [[ -s "$FSLR32K_SPHERE" && -s "$FSLR5K_SPHERE" ]] || {
        echo "[ERROR] fsLR sphere resources not found."
        exit 1
    }

    for depth in "${DEPTH_ARRAY[@]}"; do

        DEPTH_STR=$(awk -v d="$depth" 'BEGIN { printf "%.2f", d }')

        NATIVE_PROFILE="${TMP_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-${ANAT_SPACE}_map-${MPC_ACQ}_label-swm_depth-${DEPTH_STR}mm.func.gii"

        FSLR32K_PROFILE="${TMP_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-fsLR32k_map-${MPC_ACQ}_label-swm_depth-${DEPTH_STR}mm.func.gii"

        FSLR5K_PROFILE="${TMP_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-fsLR5k_map-${MPC_ACQ}_label-swm_depth-${DEPTH_STR}mm.func.gii"

        # Native anatomical space -> fsLR-32k
        wb_command -metric-resample \
            "$NATIVE_PROFILE" \
            "$NATIVE_SPHERE_GII" \
            "$FSLR32K_SPHERE" \
            BARYCENTRIC \
            "$FSLR32K_PROFILE" || {
                echo "[ERROR] Resampling to fsLR-32k failed."
                exit 1
            }

        # fsLR-32k -> fsLR-5k
        wb_command -metric-resample \
            "$FSLR32K_PROFILE" \
            "$FSLR32K_SPHERE" \
            "$FSLR5K_SPHERE" \
            BARYCENTRIC \
            "$FSLR5K_PROFILE" || {
                echo "[ERROR] Resampling to fsLR-5k failed."
                exit 1
            }

        [[ -s "$FSLR32K_PROFILE" && -s "$FSLR5K_PROFILE" ]] || {
            echo "[ERROR] Resampled profile not found or empty."
            exit 1
        }

    done
done

# ------------------------------------------------------------ #
# 13-3. Merge depth-wise profiles
# ------------------------------------------------------------ #

echo "[INFO] Merging depth-wise profiles"

MPC_ACQ_DIR="${MPC_DIR}/acq-${MPC_ACQ}"
mkdir -p "$MPC_ACQ_DIR"

for HEMI in L R; do

    for SPACE in "$ANAT_SPACE" fsLR32k fsLR5k; do

        PROFILE_OUT="${MPC_ACQ_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-${SPACE}_map-${MPC_ACQ}_label-swm_profiles.func.gii"

        MERGE_ARGS=()

        for depth in "${DEPTH_ARRAY[@]}"; do

            DEPTH_STR=$(awk -v d="$depth" 'BEGIN { printf "%.2f", d }')

            PROFILE="${TMP_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-${SPACE}_map-${MPC_ACQ}_label-swm_depth-${DEPTH_STR}mm.func.gii"

            [[ -s "$PROFILE" ]] || {
                echo "[ERROR] Input profile not found:"
                echo "        $PROFILE"
                exit 1
            }

            MERGE_ARGS+=(-metric "$PROFILE")

        done

        echo "[INFO] Merging ${HEMI} hemisphere ${SPACE} profiles"

        wb_command -metric-merge \
            "$PROFILE_OUT" \
            "${MERGE_ARGS[@]}" || {
                echo "[ERROR] Failed to merge profiles:"
                echo "        $PROFILE_OUT"
                exit 1
            }

        [[ -s "$PROFILE_OUT" ]] || {
            echo "[ERROR] Merged profile not found or empty:"
            echo "        $PROFILE_OUT"
            exit 1
        }

    done
done

# ------------------------------------------------------------ #
# 13-4. Generate MPC from fsLR-5k profiles
# ------------------------------------------------------------ #

echo "[INFO] Generating MPC from fsLR-5k profiles"

for HEMI in L R; do

    FSLR5K_PROFILE="${MPC_ACQ_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-fsLR5k_map-${MPC_ACQ}_label-swm_intensity-profiles.func.gii"

    MPC_OUT="${MPC_ACQ_DIR}/${BIDS_PREFIX}_hemi-${HEMI}_space-fsLR5k_map-${MPC_ACQ}_desc-MPC.npy"

    [[ -s "$FSLR5K_PROFILE" ]] || {
        echo "[ERROR] fsLR-5k profile not found:"
        echo "        $FSLR5K_PROFILE"
        exit 1
    }

    echo "[INFO] Generating ${HEMI} hemisphere MPC"

    python3 "${SWIM_DIR}/scripts/surf2mpc.py" \
        --profile "$FSLR5K_PROFILE" \
        --output "$MPC_OUT" || {
            echo "[ERROR] MPC generation failed."
            exit 1
        }

    [[ -s "$MPC_OUT" ]] || {
        echo "[ERROR] MPC not found or empty:"
        echo "        $MPC_OUT"
        exit 1
    }

done

echo "[INFO] Microstructural profiles and MPC generated successfully."


# ------------------------------------------------------------ #
# 14. Save configuration and finalize
# ------------------------------------------------------------ #

echo "[STEP 8] Saving configuration"


# ------------------------------------------------------------ #
# 14-1. Define configuration file
# ------------------------------------------------------------ #

CONFIG_FILE="${CONFIG_DIR}/${BIDS_PREFIX}_acq-${MPC_ACQ}_desc-swm_config.txt"


# ------------------------------------------------------------ #
# 14-2. Save processing parameters
# ------------------------------------------------------------ #

{
    echo "SWiM MPC-SWM Configuration"
    echo "=========================="
    echo ""

    printf "%-25s %s\n" "Date:" "$(date '+%Y-%m-%dT%H:%M:%S%z')"
    printf "%-25s %s\n" "Subject:" "$id"
    printf "%-25s %s\n" "Session:" "${ses:-n/a}"
    printf "%-25s %s\n" "BIDS prefix:" "$BIDS_PREFIX"
    echo ""

    echo "[Input files]"
    printf "%-25s %s\n" "Anatomical reference:" "$ANAT_REF"
    printf "%-25s %s\n" "Anatomical space:" "$ANAT_SPACE"
    printf "%-25s %s\n" "Microstructural image:" "$MICROSTRUCTURAL_IMG"
    printf "%-25s %s\n" "Registration image:" "$MICROSTRUCTURAL_REG"
    echo ""

    echo "[Processing parameters]"
    printf "%-25s %s\n" "Acquisition:" "$MPC_ACQ"
    printf "%-25s %s\n" "SWM depths (mm):" "$SWM_DEPTHS"
    printf "%-25s %s\n" "Nonlinear registration:" "$NONLINEAR"
    printf "%-25s %s\n" "Threads:" "$THREADS"
    echo ""

    echo "[Output directories]"
    printf "%-25s %s\n" "Output:" "$OUT_DIR"
    printf "%-25s %s\n" "Anatomical:" "$ANAT_DIR"
    printf "%-25s %s\n" "Surfaces:" "$SURF_DIR"
    printf "%-25s %s\n" "Intermediate:" "$INTERMEDIATE_DIR"
    printf "%-25s %s\n" "Configuration:" "$CONFIG_DIR"
    printf "%-25s %s\n" "MPC:" "$MPC_DIR"
    printf "%-25s %s\n" "Transforms:" "$XFM_DIR"
    echo ""

    echo "[Parcellations]"
    printf "%s\n" "${PARC_ATLASES[@]}"
    echo ""

    echo "[Temporary files]"
    printf "%-25s %s\n" "Keep temporary files:" "$KEEP_TMP"
    printf "%-25s %s\n" "Temporary directory:" "$TMP_DIR"

} > "$CONFIG_FILE" || {
    echo "[ERROR] Failed to save configuration:"
    echo "        $CONFIG_FILE"
    exit 1
}


# ------------------------------------------------------------ #
# 14-3. Validate configuration file
# ------------------------------------------------------------ #

[[ -s "$CONFIG_FILE" ]] || {
    echo "[ERROR] Configuration file not found or empty:"
    echo "        $CONFIG_FILE"
    exit 1
}

echo "[INFO] Configuration saved:"
echo "       $CONFIG_FILE"


# ------------------------------------------------------------ #
# 14-4. Finalize
# ------------------------------------------------------------ #

echo ""
echo "============================================================"
echo "[INFO] SWiM MPC-SWM processing completed successfully."
echo "       Subject: ${BIDS_PREFIX}"
echo "       Acquisition: ${MPC_ACQ}"
echo "       Anatomical space: ${ANAT_SPACE}"
echo "       Output directory: ${OUT_DIR}"
echo "============================================================"
