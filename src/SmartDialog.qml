pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Modal {
    id: dialog
    objectName:"smartDialog"
    heading:listId ? qsTr("Edit smart playlist") : qsTr("New smart playlist")
    targetWidth:ui.px(534)
    property int listId:0
    property string genre:""
    property string modelId:""
    property string review:""
    property int minRating:0
    property bool favorite:false
    property string album:""
    readonly property var rule:({genre:genre,model:modelId,review:review,album:album,
        min_rating:minRating,favorite:favorite,text:query.text.trim(),
        bpm_min:Number(low.text)||0,bpm_max:Number(high.text)||0})
    function show(list) {
        const r=list?list.rule:{}
        listId=list?list.id:0
        title.text=list?list.name:""
        genre=r.genre||(!list?collection.genreFilter:"")
        modelId=r.model||(!list?collection.modelFilter:"")
        album=r.album||(!list&&win.page==="album"?win.albumName:"")
        review=r.review||(!list&&win.page==="review"&&collection.reviewTab!=="archive"?collection.reviewTab||"unreviewed":"")
        favorite=!!r.favorite||(!list&&win.page==="favorites")
        minRating=r.min_rating||0
        query.text=list?r.text||"":search.text.trim()
        low.text=r.bpm_min||""
        high.text=r.bpm_max||""
        open()
    }
    onOpened:{title.forceActiveFocus();title.selectAll()}
    confirmText:listId?qsTr("Save"):qsTr("Create")
    canAccept:!!title.text.trim()&&(!low.text||low.acceptableInput)&&(!high.text||high.acceptableInput)
        &&(!high.text||rule.bpm_min<=rule.bpm_max)
    onAccepted:if(canAccept)backend.request({op:"smart",name:title.text.trim(),id:listId||null,rule:rule})
    Txt {
        text:qsTr("Tracks matching all your rules appear here automatically.")
        Layout.fillWidth:true;wrapMode:Text.Wrap;color:ui.muted
    }
    Field {id:title;objectName:"smartName";Layout.fillWidth:true;placeholderText:qsTr("Playlist name");maximumLength:90}
    Field {id:query;objectName:"smartSearch";Layout.fillWidth:true;symbol:"search";maximumLength:240;placeholderText:qsTr("Title, artist, tags or prompt")}
    RowLayout {
        Layout.fillWidth:true
        Tagline {Layout.fillWidth:true;text:qsTr("Minimum rating")}
        Stars {objectName:"smartStar";value:dialog.minRating;onRated:n=>dialog.minRating=n}
        Btn {symbol:"x";hint:qsTr("Clear");enabled:dialog.minRating>0;onClicked:dialog.minRating=0}
    }
    GridLayout {
        Layout.fillWidth:true;columns:2;rowSpacing:8;columnSpacing:10
        Tagline {text:qsTr("Genre")}
        Tagline {text:qsTr("Model")}
        Pick {
            Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:64
            value:dialog.genre
            items:[{key:"",label:qsTr("All genres")}].concat([...new Set(win.genreChoices.concat(dialog.genre?[dialog.genre]:[]))].map(n=>({key:n,label:n})))
            onSelected:k=>dialog.genre=k
        }
        Pick {
            Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:64
            value:dialog.modelId
            items:[{key:"",label:qsTr("All models")},{key:"import",label:qsTr("Imported")},{key:"dj-mix",label:qsTr("DJ set"),icon:"disc-3"}].concat(win.allModels.map(m=>({key:m.id,label:ui.model(m.id),icon:ui.modelIcon(m.id)})))
            onSelected:k=>dialog.modelId=k
        }
        Tagline{text:qsTr("Review")}
        Tagline{text:qsTr("Album")}
        Pick {
            Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:64
            objectName:"smartStatus"
            value:dialog.review
            items:[{key:"",label:qsTr("Any decision")},{key:"unreviewed",label:qsTr("Unreviewed")},ui.decision("shortlist"),ui.decision("winner")]
            onSelected:k=>dialog.review=k
        }
        Pick {
            Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:64
            value:dialog.album
            items:[{key:"",label:qsTr("All albums")}].concat([...new Set(Object.keys(win.albums).concat(dialog.album?[dialog.album]:[]))].sort().map(n=>({key:n,label:n})))
            onSelected:k=>dialog.album=k
        }
    }
    RowLayout {
        Layout.fillWidth:true
        Tagline{Layout.fillWidth:true;text:qsTr("Tempo")}
        Field{id:low;objectName:"smartLow";validator:IntValidator{bottom:1;top:999;locale:"C"}
            maximumLength:3;implicitWidth:80;placeholderText:qsTr("Min")}
        Txt{text:"–";color:ui.muted}
        Field{id:high;objectName:"smartHigh";validator:IntValidator{bottom:1;top:999;locale:"C"}
            maximumLength:3;implicitWidth:80;placeholderText:qsTr("Max")}
        Txt{text:"BPM";color:ui.muted}
    }
    Flip{objectName:"smartFavorite";Layout.fillWidth:true;text:qsTr("Favorites only");on:dialog.favorite;onToggledTo:b=>dialog.favorite=b}
}
