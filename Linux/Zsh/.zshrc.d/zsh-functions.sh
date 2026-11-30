enablePyenv() {
    export PYENV_ROOT="$HOME/.pyenv"
    eval "$(pyenv init --path)"
    eval "$(pyenv init -)"
    eval "$(pyenv virtualenv-init -)"
}

cat() {
    local style="changes,grid,header-filename,numbers,snip"
    local paging="--paging=auto"
    local -a args=()

    local plain=false
    local nonumbers=false

    for arg in "$@"; do
        if [[ "$arg" == "--help" || "$arg" == "-h" ]]; then
            cat <<'EOF'
Usage: cat [OPTIONS] [FILES...]

Display files using bat with a customized theme and layout.

Options:
  -h, --help       Show this help message
  -P, --plain      Plain output without decorations
  -n, --no-numbers Disable line numbers
  -p, --no-paging  Disable paging

Short options may be combined:
  -Pn
  -np
  -Pnp

Examples:
  cat file.txt
  cat -P file.txt
  cat -np file.txt
  cat file1.txt file2.txt
EOF
            return 0
        fi

        if [[ "$arg" == --* ]]; then
            # Long options
            case "$arg" in
                --plain)
                    plain=true
                    ;;
                --no-numbers)
                    nonumbers=true
                    ;;
                --no-paging)
                    paging="--paging=never"
                    ;;
                *)
                    args+=("$arg")
                    ;;
            esac

        elif [[ "$arg" == -* ]]; then
            # Short options, possibly combined
            for (( i = 1; i < ${#arg}; i++ )); do
                case "${arg:i:1}" in
                    P)
                        plain=true
                        ;;
                    n)
                        nonumbers=true
                        ;;
                    p)
                        paging="--paging=never"
                        ;;
                    *)
                        echo "Unknown option -${arg:i:1}" >&2
                        return 1
                        ;;
                esac
            done

        else
            args+=("$arg")
        fi
    done

    if $plain && $nonumbers; then
        echo "Error: --plain and --no-numbers cannot be used together." >&2
        return 1
    fi

    if $plain; then
        style="plain"
    elif $nonumbers; then
        style="header,grid"
    fi

    command bat \
        --theme "Visual Studio Dark+" \
        --wrap auto \
        --color always \
        --squeeze-blank \
        --style="$style" \
        $paging \
        "${args[@]}"

    echo
}

compressVideos() {
    if [[ "$1" == "--help" || "$1" == "-h" ]]; then
        cat <<'EOF'
Usage: compressVideos <file|directory>

Compress video files using Intel Quick Sync Video
(h264_qsv).

For a directory:
  The original files are moved to:
    <directory>/Original/

  The compressed files are written to:
    <directory>/Final/

For a single file:
  The original file remains unchanged.

  The compressed file is written alongside it as:
    <filename> - Compressed.<ext>

Options:
  -h, --help    Show this help message

Examples:
  compressVideos ~/Videos
  compressVideos "/path/to/videos"
  compressVideos ~/Videos/movie.mkv
EOF
        return 0
    fi

    if [[ -z "$1" ]]; then
        echo "Usage: compressVideos <file|directory>"
        echo "Try 'compressVideos --help' for more information."
        return 1
    fi

    local basePath="$1"
    local cpuCount
    cpuCount=$(nproc)

    if [[ -f "$basePath" ]]; then
        local directory filename extension basename outputFile

        directory="${basePath:h}"
        filename="${basePath:t}"
        extension="${filename##*.}"
        basename="${filename%.*}"

        outputFile="$directory/${basename} - Compressed.${extension}"

        echo "Starting compression:"
        echo "  Input:  $basePath"
        echo "  Output: $outputFile"
        echo "Using $cpuCount threads..."

        ffmpeg -y -i "$basePath" \
            -c:v h264_qsv \
            -preset slow \
            -rc_mode cqp \
            -global_quality 28 \
            -c:a copy \
            -threads "$cpuCount" \
            -qsv_device /dev/dri/renderD128 \
            "$outputFile"

        if [[ $? -eq 0 ]]; then
            echo "Finished: $filename"
            echo "Compressed file: $outputFile"
            echo "Original file was left untouched."
            return 0
        else
            echo "Failed to compress: $filename"
            return 1
        fi
    fi

    #
    # Directory
    #
    if [[ -d "$basePath" ]]; then
        mkdir -p "$basePath/Final"
        mkdir -p "$basePath/Original"

        echo "Starting compression in: $basePath"
        echo "Using $cpuCount threads..."

        local file filename outputFile

        for file in "$basePath"/*; do
            if [[ -f "$file" ]]; then
                filename="${file:t}"
                outputFile="$basePath/Final/${filename%.*}.mp4"

                echo "Compressing: $filename"

                ffmpeg -y -i "$file" \
                    -c:v h264_qsv \
                    -preset slow \
                    -rc_mode cqp \
                    -qp 28 \
                    -c:a copy \
                    -threads "$cpuCount" \
                    -qsv_device /dev/dri/renderD128 \
                    "$outputFile"

                if [[ $? -eq 0 ]]; then
                    echo "Finished: $filename - moving original to Original/"
                    mv -f "$file" "$basePath/Original/"
                else
                    echo "Failed to compress: $filename - keeping original in place."
                fi
            fi
        done

        echo "All files processed."
        echo "Compressed files: $basePath/Final"
        echo "Originals: $basePath/Original"
        return 0
    fi

    echo "Error: '$basePath' is not a valid file or directory."
    return 1
}

sendAdbMessage() {
    if [[ "$1" == "--help" || "$1" == "-h" ]]; then
        cat <<'EOF'
Usage: sendAdbMessage <message>
       sendAdbMessage <title> <message>

Send an Android notification through ADB.

Arguments:
  <message>          Send a notification with the title "Notification"
  <title> <message> Send a notification with a custom title

Options:
  -h, --help         Show this help message

Examples:
  sendAdbMessage "Hello from my computer"
  sendAdbMessage "Build Complete" "The build finished successfully."
EOF
        return 0
    fi

    if [[ -z "$1" ]]; then
        echo "Usage: sendAdbMessage <title> <message>"
        echo "       sendAdbMessage <message>"
        echo "Try 'sendAdbMessage --help' for more information."
        return 1
    fi

    local title message

    if [[ -z "$2" ]]; then
        title="Notification"
        message="$1"
    else
        title="$1"
        message="$2"
    fi

    local escapedTitle="${title// /\\ }"
    local escapedMessage="${message// /\\ }"

    adb shell cmd notification post \
        -t "$escapedTitle" \
        myTag \
        "$escapedMessage" > /dev/null
}