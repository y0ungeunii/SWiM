#!/usr/bin/env python3

"""
Mesh I/O utilities for SWiM.

Supported formats:
    - FreeSurfer surface
    - GIFTI surface (.surf.gii)
"""

import argparse
from pathlib import Path

import nibabel as nib
import numpy as np


# ------------------------------------------------------------ #
# 1. Load mesh geometry
# ------------------------------------------------------------ #

def load_mesh_geometry(input_file):

    input_file = Path(input_file)

    if not input_file.is_file():
        raise FileNotFoundError(
            f"Surface file not found: {input_file}"
        )

    suffix = "".join(input_file.suffixes)
    volume_info = None

    # FreeSurfer surface
    if suffix in (".white", ".pial"):

        coords, faces, volume_info = (
            nib.freesurfer.io.read_geometry(
                str(input_file),
                read_metadata=True
            )
        )

    # GIFTI surface
    elif suffix.endswith(".surf.gii"):

        gii = nib.load(str(input_file))

        coords = None
        faces = None

        for array in gii.darrays:

            if array.intent == "NIFTI_INTENT_POINTSET":
                coords = array.data

            elif array.intent == "NIFTI_INTENT_TRIANGLE":
                faces = array.data

        if coords is None or faces is None:
            raise ValueError(
                f"Invalid GIFTI surface: {input_file}"
            )

    else:
        raise ValueError(
            f"Unsupported surface format: {input_file}"
        )

    return {
        "coords": np.asarray(coords),
        "faces": np.asarray(faces),
        "volume_info": volume_info
    }


# ------------------------------------------------------------ #
# 2. Write GIFTI surface
# ------------------------------------------------------------ #

def write_gifti(output_file, surf_dict):

    output_file = Path(output_file)

    coords = np.asarray(
        surf_dict["coords"],
        dtype=np.float32
    )

    faces = np.asarray(
        surf_dict["faces"],
        dtype=np.int32
    )

    if coords.ndim != 2 or coords.shape[1] != 3:
        raise ValueError("Invalid vertex coordinates.")

    if faces.ndim != 2 or faces.shape[1] != 3:
        raise ValueError("Invalid triangle connectivity.")

    if faces.size and (
        faces.min() < 0 or faces.max() >= len(coords)
    ):
        raise ValueError("Face indices are out of range.")

    pointset = nib.gifti.GiftiDataArray(
        data=coords,
        intent="NIFTI_INTENT_POINTSET"
    )

    triangles = nib.gifti.GiftiDataArray(
        data=faces,
        intent="NIFTI_INTENT_TRIANGLE"
    )

    # Preserve FreeSurfer volume geometry metadata
    volume_info = surf_dict.get("volume_info")

    if volume_info is not None:

        cras = volume_info["cras"]

        for key, value in zip(
            ("VolGeomC_R", "VolGeomC_A", "VolGeomC_S"),
            cras
        ):
            pointset.meta[key] = f"{float(value):.6f}"

    gii = nib.gifti.GiftiImage(
        darrays=[pointset, triangles]
    )

    nib.save(gii, str(output_file))


# ------------------------------------------------------------ #
# 3. Save mesh geometry
# ------------------------------------------------------------ #

def save_mesh_geometry(output_file, surf_dict):

    """
    Save mesh geometry in GIFTI format.
    """

    write_gifti(output_file, surf_dict)


# ------------------------------------------------------------ #
# 4. Convert FreeSurfer surface to GIFTI
# ------------------------------------------------------------ #

def convert_surface_to_gifti(input_file, output_file):

    """
    Convert a FreeSurfer surface to GIFTI format.
    """

    surf_dict = load_mesh_geometry(input_file)

    save_mesh_geometry(
        output_file,
        surf_dict
    )

    if not Path(output_file).is_file():
        raise RuntimeError(
            f"Failed to create GIFTI surface: {output_file}"
        )


# ------------------------------------------------------------ #
# 5. Command-line interface
# ------------------------------------------------------------ #

def main():

    parser = argparse.ArgumentParser(
        description="Convert FreeSurfer surface to GIFTI."
    )

    parser.add_argument(
        "input_surface",
        help="Input FreeSurfer surface"
    )

    parser.add_argument(
        "output_surface",
        help="Output GIFTI surface"
    )

    args = parser.parse_args()

    convert_surface_to_gifti(
        args.input_surface,
        args.output_surface
    )


if __name__ == "__main__":
    main()
