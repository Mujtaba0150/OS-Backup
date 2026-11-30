cat() {
    local style="changes,grid,header-filename,numbers,snip"
    local paging="--paging=auto"
    local args=()

    local plain=false
    local nonumbers=false

    for arg in "$@"; do
        if [[ "$arg" == --* ]]; then
            # long options
            case "$arg" in
                --plain) plain=true ;;
                --no-numbers) nonumbers=true ;;
                --no-paging) paging="--paging=never" ;;
                *) args+=("$arg") ;;
            esac
        elif [[ "$arg" == -* ]]; then
            # short options, possibly combined
            for ((i=1; i<${#arg}; i++)); do
                case "${arg:i:1}" in
                    P) plain=true ;;
                    n) nonumbers=true ;;
                    p) paging="--paging=never" ;;
                    *) echo "Unknown option -${arg:i:1}" >&2; return 1 ;;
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

    bat --theme "Visual Studio Dark+" \
        --wrap auto \
        --color always \
        --squeeze-blank \
        --style="$style" \
        $paging \
        "${args[@]}"

    echo
}

compressVideos() {
    # Check if a directory argument is provided
    if [ -z "$1" ]; then
        echo "Usage: compressVideos <directory>"
        return 1
    fi

    local baseDir="$1"

    # Ensure the base directory exists
    if [ ! -d "$baseDir" ]; then
        echo "Error: Directory '$baseDir' does not exist."
        return 1
    fi

    # Create output directories
    mkdir -p "$baseDir/Final"
    mkdir -p "$baseDir/Original"

    local cpuCount
    cpuCount=$(nproc)

    echo "Starting compression in: $baseDir"
    echo "Using $cpuCount threads..."

    # Loop through all files in the base directory
    for file in "$baseDir"/*; do
        if [ -f "$file" ]; then
            local filename
            filename=$(basename "$file")
            local outputFile="$baseDir/Final/${filename%.*}.mp4"

            echo "Compressing: $filename"
            
            ffmpeg -y -i "$file" \
                -c:v h264_qsv \
                -preset slow \
                -crf 28 \
                -c:a copy \
                -threads "$cpuCount" \
                -qsv_device /dev/dri/renderD128 \
                "$outputFile"

            # ffmpeg -y -i "$file" \
            #     -c:v libx264 \
            #     -preset slow \
            #     -crf 28 \
            #     -c:a copy \
            #     -threads "$cpuCount" \
            #     "$outputFile"

            if [ $? -eq 0 ]; then
                echo "Finished: $filename - moving original to Original/"
                mv -f "$file" "$baseDir/Original/"
            else
                echo "Failed to compress: $filename - keeping original in place."
            fi
        fi
    done

    echo "All files processed. Compressed files in '$baseDir/Final', originals in '$baseDir/Original'."
}

sendAdbMessage() {

if [ -z "$1" ]; then
        echo "Usage: sendAdbMessage <title> <message>"
        echo "Usage: sendAdbMessage <message>"
        return 1
fi

if [ -z "$2" ]; then
    local title="Notification"
    local message="$1"
else
    local title="$1"
    local message="$2"
fi

escapedTitle="${title// /\\ }"
escapedMessage="${message// /\\ }"

adb shell cmd notification post -t "$escapedTitle" myTag "$escapedMessage" > /dev/null

}